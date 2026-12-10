import logging

# Libraries that log full request URLs at INFO. Outbound URLs can carry secrets (for example the
# Google Play purchase token is part of the verification URL), so they must never reach the logs.
_URL_LOGGING_LIBRARIES = ("httpx", "httpcore")


def configure_logging(level: str = "INFO") -> None:
    logging.basicConfig(
        level=level.upper(),
        format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
    )
    for name in _URL_LOGGING_LIBRARIES:
        logging.getLogger(name).setLevel(logging.WARNING)
