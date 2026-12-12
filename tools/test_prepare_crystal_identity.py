import hashlib
import unittest
from types import SimpleNamespace as S
from prepare_crystal_identity import build_rows, snapshot_status

def user(uid, subject, disabled=False):
    return S(uid=uid,disabled=disabled,provider_data=[S(provider_id="apple.com",uid=subject)])
def doc(uid, count, reservations=None):
    return S(id=uid,to_dict=lambda:{"completedCount":count,"reservations":{} if reservations is None else reservations})

class StageTests(unittest.TestCase):
    def setUp(self):
        self.users=[user("old-a","apple-a"),user("old-b","apple-b")]
        self.uids=["old-a","old-b"]
    def test_uid_preserved_without_raw_subject(self):
        rows=build_rows(self.users,[],self.uids,2,0)
        self.assertIn((hashlib.sha256(b"apple-a").hexdigest(),"old-a",0),rows)
        self.assertEqual(len(rows),2)
    def test_completed_quota_preserved(self):
        rows=build_rows(self.users,[doc("old-a",2)],self.uids,2,1)
        self.assertEqual(sum(row[2] for row in rows),2)
    def test_source_changes_fail_closed(self):
        with self.assertRaises(ValueError):
            build_rows(self.users,[],["old-a"],2,0)
        with self.assertRaises(ValueError):
            build_rows(self.users,[doc("old-a",1)],self.uids,2,0)
        with self.assertRaises(ValueError):
            build_rows([user("old-a","same"),user("old-b","same")],[],self.uids,2,0)
    def test_reservations_and_unknown_owners_rejected(self):
        for docs in ([doc("old-a",1,{"pending":1})],[doc("missing",1)],[doc("old-a",True)]):
            with self.assertRaises(ValueError):
                build_rows(self.users,docs,self.uids,2,1)
    def test_snapshot_never_overwrites_existing_mapping(self):
        rows=build_rows(self.users,[],self.uids,2,0)
        self.assertEqual(snapshot_status([],rows),"ready_to_stage")
        self.assertEqual(snapshot_status(rows,rows),"already_staged")
        with self.assertRaises(ValueError):
            snapshot_status(rows[:1],rows)

if __name__=="__main__":
    unittest.main()
