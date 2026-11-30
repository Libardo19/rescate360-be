import json

import pytest

from app.core.config import get_settings
from app.integrations import firebase_client


@pytest.fixture(autouse=True)
def sin_credenciales(monkeypatch):
    monkeypatch.setattr(get_settings(), "firebase_credentials_json", "")
    monkeypatch.setattr(get_settings(), "firebase_credentials_path", "")


def test_sin_credenciales_no_envia():
    assert not firebase_client.configurado()
    assert firebase_client.enviar_push(["token"], "titulo", "cuerpo") == []


def test_usa_la_ruta_en_local(monkeypatch):
    monkeypatch.setattr(get_settings(), "firebase_credentials_path", "/secretos/firebase.json")
    assert firebase_client.configurado()
    assert firebase_client._credencial() == "/secretos/firebase.json"


def test_el_json_tiene_prioridad_sobre_la_ruta(monkeypatch):
    monkeypatch.setattr(get_settings(), "firebase_credentials_path", "/secretos/firebase.json")
    monkeypatch.setattr(get_settings(), "firebase_credentials_json", json.dumps({"project_id": "rescate360"}))
    assert firebase_client._credencial() == {"project_id": "rescate360"}
