from functools import lru_cache
from typing import List

from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "NETRA SIAGA API"
    app_version: str = "0.1.0"
    app_env: str = "development"
    app_base_url: str = "http://localhost:8000"
    cors_origins: str = "http://localhost:3000,http://localhost:8080"

    database_url: str = "sqlite+aiosqlite:///./netra_local.db"
    valkey_url: str = "memory://"

    jwt_secret: str = "CHANGE_ME_DEV_ONLY_SECRET_AT_LEAST_32_CHARS"
    jwt_algorithm: str = "HS256"
    jwt_access_ttl_minutes: int = 60
    jwt_refresh_ttl_days: int = 7

    magma_base_url: str = "https://vsi.esdm.go.id/data/api"
    magma_app_id: str = "REPLACE_ME"
    magma_secret_key: str = "REPLACE_ME"
    magma_enabled: bool = True
    magma_scheduler_enabled: bool = False
    magma_rate_limit_per_minute: int = 50
    magma_rate_limit_per_day: int = 4500
    magma_min_poll_interval_seconds: int = 3

    ai_enabled: bool = False
    ai_base_url: str = "http://llama-server:8080"
    ai_model_name: str = "Qwen/Qwen3-1.7B"
    ai_model_path: str = "/models/qwen3-1.7b-instruct-q4.gguf"
    ai_timeout_seconds: float = 30.0

    ntfy_enabled: bool = False
    ntfy_base_url: str = "http://ntfy:80"

    sos_escalation_timeout_seconds: int = 180
    location_retention_days: int = 30
    helper_availability_max_age_hours: int = 24
    app_rate_limit_per_minute: int = 180

    @field_validator("magma_min_poll_interval_seconds")
    @classmethod
    def enforce_min_poll_interval(cls, value: int) -> int:
        # Hackathon technical rule forbids polling MAGMA faster than 3 seconds.
        return max(3, value)

    @property
    def cors_origin_list(self) -> List[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

    @property
    def is_postgres(self) -> bool:
        return self.database_url.startswith("postgresql")

    @property
    def magma_credentials_configured(self) -> bool:
        return (
            self.magma_enabled
            and bool(self.magma_app_id)
            and bool(self.magma_secret_key)
            and self.magma_app_id != "REPLACE_ME"
            and self.magma_secret_key != "REPLACE_ME"
        )

    def validate_production_safety(self) -> None:
        if self.app_env.lower() == "production":
            if "CHANGE_ME" in self.jwt_secret or len(self.jwt_secret) < 32:
                raise ValueError("JWT_SECRET must be a random string >= 32 chars in production.")


@lru_cache
def get_settings() -> Settings:
    return Settings()
