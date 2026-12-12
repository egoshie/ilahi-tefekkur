import unittest
from types import SimpleNamespace as S
from backend_migration_audit import bounded, identity_inventory, classify_uid, quota_inventory

def user(uid, *subjects, disabled=False):
    return S(uid=uid,disabled=disabled,provider_data=[S(provider_id="apple.com",uid=s) for s in subjects])
def doc(uid, count, reservations=None):
    return S(id=uid,to_dict=lambda:{"completedCount":count,"reservations":{} if reservations is None else reservations})

class AuditTests(unittest.TestCase):
    def test_valid_mapping_preserves_existing_uid(self):
        categories,mapping=identity_inventory([user("legacy-uid","apple-sub"),user("other")])
        self.assertEqual(mapping,{"apple-sub":"legacy-uid"})
        self.assertEqual(categories["other"],"no_apple_provider")
    def test_duplicate_subject_blocks_both_accounts_even_disabled(self):
        categories,mapping=identity_inventory([user("a","same"),user("b","same",disabled=True)])
        self.assertEqual(mapping,{})
        self.assertEqual(set(categories.values()),{"apple_subject_conflict"})
    def test_disabled_and_malformed_not_mapped(self):
        categories,mapping=identity_inventory([user("a","x",disabled=True),user("b",""),user("c","x","y")])
        self.assertEqual(mapping,{})
        self.assertEqual(categories["a"],"disabled")
        self.assertEqual(categories["b"],"invalid_apple_provider")
        self.assertEqual(categories["c"],"invalid_apple_provider")
    def test_quota_preserves_completed_counts_not_reservations(self):
        categories,_=identity_inventory([user("a","s")])
        report=quota_inventory([doc("a",2,{"request":123}),doc("missing",3),doc("bad",True),doc("bad2",4)],categories)
        self.assertEqual(report["completed_total"],5)
        self.assertEqual(report["invalid_completed_count"],2)
        self.assertEqual(report["documents_with_reservation_entries"],1)
        self.assertEqual(report["identity_not_found_in_auth"],3)
        self.assertEqual(classify_uid("deleted:hash",categories),"deleted_tombstone")
    def test_scan_cap_never_returns_partial_report_as_complete(self):
        self.assertEqual(bounded(iter([1,2]),2),[1,2])
        with self.assertRaises(RuntimeError):
            bounded(iter([1,2,3]),2)

if __name__=="__main__":
    unittest.main()
