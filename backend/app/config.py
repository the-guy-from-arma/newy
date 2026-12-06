from functools import lru_cache

from pydantic import EmailStr, SecretStr, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    database_url: str = "sqlite:///./gigos.db"
    jwt_secret: str = "dev-secret"
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 60 * 24 * 7
    cors_origins: list[str] = ["http://localhost:3000", "http://localhost:8080"]
    seed_demo_accounts: bool = False
    gemini_api_key: str = ""
    gemini_model: str = ""
    owner_email: EmailStr | None = None
    owner_password: SecretStr | None = None

    @model_validator(mode="after")
    def owner_credentials(self):
        if bool(self.owner_email) != bool(self.owner_password):
            raise ValueError("Set OWNER_EMAIL and OWNER_PASSWORD together")
        if self.owner_password:
            password = self.owner_password.get_secret_value()
            if len(password) < 12 or len(password.encode("utf-8")) > 72:
                raise ValueError("OWNER_PASSWORD must be at least 12 characters and at most 72 UTF-8 bytes")
        return self

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    @field_validator("database_url", mode="before")
    @classmethod
    def normalize_database_url(cls, value: str) -> str:
        if value.startswith("postgresql://"):
            return value.replace("postgresql://", "postgresql+psycopg://", 1)
        return value

    @field_validator("cors_origins", mode="before")
    @classmethod
    def split_origins(cls, value: str | list[str]) -> list[str]:
        if isinstance(value, str):
            return [origin.strip() for origin in value.split(",") if origin.strip()]
        return value


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
