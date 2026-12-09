param(
    [string]$ResourceGroup = 'rg-rescate360',
    [string]$Location = 'westus2',
    [string]$AcrName = 'acrrescate360sa1',
    [string]$PostgresName = 'psql-rescate360-sa1-northcentralus',
    [string]$PostgresLocation = 'northcentralus',
    [string]$StorageAccountName = 'strescate360sa1',
    [string]$ContainerName = 'evidencias',
    [string]$EnvironmentName = 'env-rescate360',
    [string]$DatabaseName = 'rescate360',
    [string]$AdminUser = 'rescateadmin',
    [string]$AdminPassword = '',
    [switch]$Forzar
)

$ErrorActionPreference = 'Stop'
$env:AZURE_CORE_ONLY_SHOW_ERRORS = 'true'

# En PowerShell 5.1, ErrorActionPreference no detiene los comandos externos: hay que mirar el codigo de salida.
function Comprobar-ExitCode([string]$mensaje) {
    if ($LASTEXITCODE -ne 0) {
        throw $mensaje
    }
}

$envFile = Join-Path (Get-Location) '.env.azure'
if ((Test-Path -LiteralPath $envFile) -and -not $Forzar) {
    throw "Ya existe $envFile. Este script genera contrasena y JWT nuevos y lo sobrescribe; usa -Forzar solo si vas a crear todo desde cero."
}

az account show -o none
Comprobar-ExitCode 'No se pudo autenticar con Azure. Ejecuta az login.'
if (-not $AdminPassword) {
    $AdminPassword = 'Rc' + [guid]::NewGuid().ToString('N') + '!'
}

az group create -n $ResourceGroup -l $Location -o none
Comprobar-ExitCode 'Fallo: az group create.'
az acr create -n $AcrName -g $ResourceGroup --sku Standard --admin-enabled true -o none
Comprobar-ExitCode 'Fallo: az acr create.'

az postgres flexible-server create `
    -n $PostgresName -g $ResourceGroup -l $PostgresLocation `
    --admin-user $AdminUser --admin-password $AdminPassword `
    --sku-name B1ms --storage-size 32 --version 16 `
    --public-access 0.0.0.0 -o none
Comprobar-ExitCode 'Fallo: az postgres flexible-server create.'

az postgres flexible-server parameter set `
    -g $ResourceGroup -s $PostgresName --name azure.extensions --value POSTGIS,UNACCENT -o none
Comprobar-ExitCode 'Fallo: az postgres flexible-server parameter set.'

az postgres flexible-server db create `
    -g $ResourceGroup -s $PostgresName -d $DatabaseName -o none
Comprobar-ExitCode 'Fallo: az postgres flexible-server db create.'

az postgres flexible-server firewall-rule create `
    -g $ResourceGroup -s $PostgresName -n AllowAzure `
    --start-ip-address 0.0.0.0 --end-ip-address 0.0.0.0 -o none
Comprobar-ExitCode 'Fallo: az postgres flexible-server firewall-rule create.'

az storage account create `
    -n $StorageAccountName -g $ResourceGroup -l $Location `
    --sku Standard_LRS --kind StorageV2 -o none
Comprobar-ExitCode 'Fallo: az storage account create.'

az storage account update `
    -n $StorageAccountName -g $ResourceGroup --allow-blob-public-access true -o none
Comprobar-ExitCode 'Fallo: az storage account update.'

az storage container create `
    -n $ContainerName --account-name $StorageAccountName --public-access blob -o none
Comprobar-ExitCode 'Fallo: az storage container create.'

$connectionString = az storage account show-connection-string `
    -n $StorageAccountName -g $ResourceGroup --query connectionString -o tsv
Comprobar-ExitCode 'Fallo: az storage account show-connection-string.'
$databaseUrl = 'postgresql+psycopg2://{0}:{1}@{2}.postgres.database.azure.com:5432/{3}?sslmode=require' -f `
    $AdminUser, [uri]::EscapeDataString($AdminPassword), $PostgresName, $DatabaseName

az containerapp env create `
    -n $EnvironmentName -g $ResourceGroup -l $Location -o none
Comprobar-ExitCode 'Fallo: az containerapp env create.'

@"
DATABASE_URL=$databaseUrl
JWT_SECRET=$([guid]::NewGuid().ToString('N'))$([guid]::NewGuid().ToString('N'))
STORAGE_BUCKET=$ContainerName
AZURE_STORAGE_ACCOUNT_NAME=$StorageAccountName
AZURE_STORAGE_CONNECTION_STRING=$connectionString
CORS_ORIGINS=["http://localhost:5173","http://127.0.0.1:5173"]
"@ | Set-Content -LiteralPath $envFile -Encoding utf8

Write-Host "Recursos creados. Secretos en $envFile (no subir al repo)."
Write-Host 'Añade tu IP al firewall si necesitas ejecutar Alembic o el script de migración desde tu PC:'
Write-Host "az postgres flexible-server firewall-rule create -g $ResourceGroup -s $PostgresName -n AllowMiIP --start-ip-address <TU_IP> --end-ip-address <TU_IP>"
