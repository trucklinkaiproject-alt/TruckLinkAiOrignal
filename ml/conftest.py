import os
import sys

# Ensure ml directory is in sys.path during pytest runs
ML_DIR = os.path.dirname(__file__)
if ML_DIR not in sys.path:
    sys.path.insert(0, ML_DIR)

# The API now treats an unset ENVIRONMENT as production (auth enforced).
# Tests exercise the explicit development bypass unless they set it themselves.
os.environ.setdefault("ENVIRONMENT", "development")
