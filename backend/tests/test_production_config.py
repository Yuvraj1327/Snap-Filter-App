import pytest
from pydantic import SecretStr

from app.config import Settings
from app.main import create_app


def prod(**overrides) -> Settings:
    base = dict(
        app_env="prod",
        supabase_url="https://abc.supabase.co",
        supabase_db_url=SecretStr("postgresql://db"),
        supabase_service_role_key=SecretStr("service-key"),
        supabase_jwt_secret=SecretStr("jwt-secret-which-is-long-enough-123456"),
        cors_origins="https://admin.example.test,https://www.example.test",
        debug=False,
        _env_file=None,
    )
    return Settings(**{**base, **overrides})


def test_a_correct_production_configuration_is_accepted():
    assert prod().production_problems() == []
    create_app(prod())  # starts without raising (the pool only opens in `lifespan`)


@pytest.mark.parametrize(
    ("overrides", "fragment"),
    [
        ({"cors_origins": "http://localhost:5173"}, "CORS_ORIGINS"),
        ({"cors_origins": "*"}, "CORS_ORIGINS"),
        ({"cors_origins": "https://a.example.test,http://b.example.test"}, "https URLs"),
        ({"cors_origins": ""}, "CORS_ORIGINS"),
        ({"debug": True}, "DEBUG"),
        ({"supabase_url": ""}, "SUPABASE_URL"),
        ({"supabase_url": "http://abc.supabase.co"}, "SUPABASE_URL"),
        ({"supabase_db_url": SecretStr("")}, "SUPABASE_DB_URL"),
        ({"supabase_service_role_key": SecretStr("")}, "SERVICE_ROLE"),
    ],
)
def test_unsafe_production_configurations_refuse_to_start(overrides, fragment):
    settings = prod(**overrides)
    assert any(fragment in p for p in settings.production_problems())
    with pytest.raises(RuntimeError, match="unsafe production configuration"):
        create_app(settings)


def test_problem_messages_never_contain_secret_values():
    message = " ".join(prod(supabase_url="", cors_origins="*").production_problems())
    assert "service-key" not in message and "postgresql://db" not in message


def test_development_and_staging_are_not_restricted():
    assert create_app(Settings(app_env="dev", _env_file=None)) is not None
    assert create_app(Settings(app_env="staging", cors_origins="http://localhost:5173", _env_file=None)) is not None
