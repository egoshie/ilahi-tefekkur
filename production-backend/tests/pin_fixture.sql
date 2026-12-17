-- Synthetic schema based on the uploaded API's referenced columns.
CREATE TABLE huzur_users(uid varchar(128) PRIMARY KEY);
CREATE TABLE dua_posts(id uuid PRIMARY KEY,author_uid varchar(128) NOT NULL REFERENCES huzur_users(uid),
  status text NOT NULL DEFAULT 'active',expires_at timestamptz NOT NULL);
CREATE TABLE community_user_restrictions(uid varchar(128),revoked_at timestamptz,ends_at timestamptz);
