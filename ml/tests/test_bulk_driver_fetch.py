"""
Bulk driver loading (audit APP-13) must return exactly what the per-broker
fetch_broker_drivers path returns, using far fewer Firestore round-trips.
"""
from api.firestore_repository import FirestoreRepository


class _Snap:
    def __init__(self, doc_id, data, parent_id=None):
        self.id = doc_id
        self._data = data
        self.exists = data is not None
        self.reference = _Ref(doc_id, parent_id)

    def to_dict(self):
        return dict(self._data) if self._data is not None else None


class _Ref:
    def __init__(self, doc_id, parent_id):
        self.id = doc_id
        self.parent = _Parent(parent_id)


class _Parent:
    def __init__(self, parent_id):
        self.parent = _ParentDoc(parent_id) if parent_id else None


class _ParentDoc:
    def __init__(self, parent_id):
        self.id = parent_id


class _Query:
    def __init__(self, docs):
        self._docs = docs

    def stream(self):
        return iter(self._docs)


class _FakeDb:
    def __init__(self, drivers, networks):
        self.drivers = drivers            # driver_id -> data
        self.networks = networks          # broker_id -> {driver_id: data}
        self.calls = 0

    # /Driver and /Broker/{id}/DriverNetwork access
    def collection(self, name):
        db = self

        class _Col:
            def where(self, field=None, op=None, value=None, filter=None):
                db.calls += 1
                if filter is not None:
                    field, op, value = filter.field_path, filter.op_string, filter.value
                vals = value if op == "in" else [value]
                return _Query([_Snap(i, d) for i, d in db.drivers.items() if d.get(field) in vals])

            def document(self, doc_id):
                class _Doc:
                    id = doc_id

                    def get(self_inner):
                        db.calls += 1
                        return _Snap(doc_id, db.drivers.get(doc_id))

                    def collection(self_inner, sub):
                        class _Sub:
                            def stream(self_s):
                                db.calls += 1
                                return iter([_Snap(i, d, doc_id) for i, d in db.networks.get(doc_id, {}).items()])
                        return _Sub()
                return _Doc()
        return _Col()

    def collection_group(self, name):
        self.calls += 1
        docs = [_Snap(i, d, b) for b, net in self.networks.items() for i, d in net.items()]
        return _Query(docs)

    def get_all(self, refs):
        self.calls += 1
        return [_Snap(r.id, self.drivers.get(r.id)) for r in refs]


def _repo(db):
    repo = FirestoreRepository.__new__(FirestoreRepository)
    repo.db = db
    repo._initialized = True
    return repo


def test_bulk_fetch_matches_per_broker_fetch():
    drivers = {
        "d1": {"broker_id": "b1", "vehicle_type": "Truck", "driver_latitude": 31.5},
        "d2": {"brokerId": "b2", "vehicle_type": "Van"},
        "d3": {"broker_id": "b9"},          # left b1 -> stale mirror must drop
        "d5": {"broker_id": "b2"},
    }
    networks = {
        "b1": {"d1": {"name": "one"}, "d3": {"name": "stale"}, "d4": {"name": "ghost"}},
        "b2": {"d2": {"name": "two"}},
        "bX": {"d1": {"name": "other broker, not requested"}},
    }
    db = _FakeDb(drivers, networks)
    repo = _repo(db)

    brokers = ["b1", "b2", "b3"]
    per_broker = {b: repo.fetch_broker_drivers(b, {"d5"}) for b in brokers}
    per_calls = db.calls
    db.calls = 0
    bulk = repo.fetch_drivers_for_brokers(brokers, {"d5"})

    def norm(m):
        return {b: sorted((d["id"], tuple(sorted((k, str(v)) for k, v in d.items()))) for d in lst)
                for b, lst in m.items()}

    assert norm(bulk) == norm(per_broker)
    assert {d["id"] for d in bulk["b1"]} == {"d1"}
    assert {d["id"] for d in bulk["b2"]} == {"d2", "d5"}
    assert all(d.get("has_active_ride") for d in bulk["b2"] if d["id"] == "d5")
    assert bulk["b3"] == []
    assert db.calls < per_calls
