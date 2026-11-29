from __future__ import annotations

import uvicorn

from .app import settings


def main() -> None:
    uvicorn.run(
        "authserver.app:app",
        host=settings.bind_host,
        port=settings.bind_port,
        workers=1,
        proxy_headers=settings.trust_proxy_headers,
        ssl_certfile=str(settings.certificate_path),
        ssl_keyfile=str(settings.certificate_key_path),
        server_header=False,
        date_header=True,
    )


if __name__ == "__main__":
    main()

