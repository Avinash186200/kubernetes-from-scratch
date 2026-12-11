"""kfsapp: a small notes API used to learn Kubernetes."""

import os

__version__ = os.environ.get("APP_VERSION", "1.0.0")
