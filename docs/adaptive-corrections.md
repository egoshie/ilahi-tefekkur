# Reviewed source catalog — staged

This is an address-only Quran source correction pipeline, not model training and not a general-purpose religious fact database. Existing immutable bundled scripture is the source of text. No user chat, answer, name, image or free-form text is submitted. Topic IDs 0–15 are the stable TopicPassages order. Do not reorder them. The public catalog contains only addresses and a revision.

Deployment is not authorized by this commit. Review the Firebase project, App Check and privacy first. Deploy only the required functions after acceptance. Configure the custom Firebase Auth claim huzurSourceReviewer=true using an authorized admin environment, never from the client. The existing default-deny Firestore rules remain in force.

Callable adaptiveCorrections operations:
- read: {action: "read"}; authenticated, App Check. Returns catalog heads, without submitting the question or topic.
- submit: {action: "submit", topic: 0, chapter: 2, verse: 155, consent: true}; requires explicit confirmation, maximum three submissions per UTC day.
- pending: {action: "pending"}; reviewer only, returns up to 50 pending anonymous proposals.
- approve: {action: "approve", id: "<proposal id>", expectedRevision: 0, verified: true}; reviewer must compare the exact verse against the bundled edition, context and topic before confirming. This is human verification, not automatic proof of relevance.
- reject: {action: "reject", id: "<proposal id>"}; reviewer only.
- rollback: {action: "rollback", topic: 0, expectedRevision: 2, target: 1}; creates a new immutable revision. Target zero restores bundled-only retrieval.

The expected revision is the current head revision (zero if none). Read and review the latest catalog after a conflict; do not automatically override a concurrent reviewer. Reviewer UI is included in the AI history menu for accounts with the reviewer claim. It displays the local verse and surrounding context before approval, and requires confirmation for rollback. The history operation {action: "history", topic: 0} returns the latest 30 revision summaries. Real Firebase Emulator/concurrency acceptance is still needed. Do not grant reviewers broadly. No live deployment was performed.
