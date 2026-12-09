enum CatalogSchema {
    static let sql = """
    CREATE TABLE meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    CREATE TABLE op_log (
      op_id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      device_id TEXT NOT NULL,
      device_seq INTEGER NOT NULL,
      wall INTEGER NOT NULL,
      logical INTEGER NOT NULL,
      batch_id TEXT,
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      schema_version INTEGER NOT NULL,
      action_json TEXT NOT NULL,
      UNIQUE(device_id, device_seq)
    );
    CREATE TABLE item (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      author_device_id TEXT NOT NULL,
      created_wall INTEGER NOT NULL,
      created_logical INTEGER NOT NULL,
      source TEXT NOT NULL,
      source_ref TEXT,
      visible INTEGER NOT NULL,
      deletion_conflict INTEGER NOT NULL,
      sort_key INTEGER NOT NULL,
      sort_year INTEGER NOT NULL,
      sort_month INTEGER NOT NULL,
      sort_day INTEGER NOT NULL,
      date_start INTEGER,
      date_end INTEGER,
      date_precision TEXT,
      date_certainty TEXT,
      date_label TEXT,
      date_origin TEXT,
      date_tz INTEGER,
      date_needs_review INTEGER NOT NULL,
      date_conflict INTEGER NOT NULL,
      title TEXT,
      title_conflict INTEGER NOT NULL,
      caption TEXT,
      caption_conflict INTEGER NOT NULL,
      favorite INTEGER NOT NULL,
      favorite_conflict INTEGER NOT NULL,
      folder_id TEXT,
      sha256 TEXT NOT NULL,
      duplicate_of TEXT,
      dhash INTEGER,
      byte_count INTEGER NOT NULL,
      mime TEXT NOT NULL,
      filename TEXT,
      width INTEGER,
      height INTEGER,
      page_count INTEGER,
      original_blob TEXT NOT NULL,
      thumbnail_blob TEXT,
      screen_blob TEXT,
      camera TEXT,
      lens TEXT,
      gps_lat REAL,
      gps_lon REAL,
      doc_type TEXT,
      issuer TEXT,
      expires_start INTEGER,
      expires_end INTEGER,
      expires_label TEXT,
      ocr_text TEXT,
      ocr_state TEXT NOT NULL,
      date_captured_json TEXT,
      date_filename_json TEXT,
      date_import_json TEXT,
      search_body TEXT NOT NULL,
      head_file_id TEXT NOT NULL,
      edited_wall INTEGER NOT NULL,
      edited_logical INTEGER NOT NULL
    );
    CREATE INDEX item_sort ON item(group_id, visible, sort_key, id);
    CREATE INDEX item_kind ON item(group_id, visible, kind, sort_key);
    CREATE INDEX item_sha ON item(group_id, sha256, visible);
    CREATE INDEX item_source ON item(group_id, source, source_ref);
    CREATE INDEX item_folder ON item(folder_id);
    CREATE INDEX item_year ON item(group_id, visible, sort_year, sort_month);
    CREATE INDEX item_edited ON item(group_id, visible, edited_wall, edited_logical, id);
    CREATE TABLE item_row (
      rowid INTEGER PRIMARY KEY,
      item_id TEXT NOT NULL UNIQUE
    );
    CREATE TABLE item_file (
      id TEXT PRIMARY KEY,
      item_id TEXT NOT NULL,
      version_no INTEGER NOT NULL,
      parent_ids TEXT NOT NULL,
      blob_id TEXT NOT NULL,
      sha256 TEXT NOT NULL,
      byte_count INTEGER NOT NULL,
      mime TEXT NOT NULL,
      filename TEXT,
      role TEXT NOT NULL,
      created_wall INTEGER NOT NULL
    );
    CREATE INDEX item_file_item ON item_file(item_id, version_no);
    CREATE TABLE derivative (
      item_file_id TEXT NOT NULL,
      role TEXT NOT NULL,
      blob_id TEXT NOT NULL,
      max_edge INTEGER NOT NULL,
      mime TEXT NOT NULL,
      byte_count INTEGER NOT NULL,
      PRIMARY KEY (item_file_id, role)
    );
    CREATE TABLE register_entry (
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      field TEXT NOT NULL,
      wall INTEGER NOT NULL,
      logical INTEGER NOT NULL,
      device_id TEXT NOT NULL,
      value_json TEXT NOT NULL,
      PRIMARY KEY (entity_type, entity_id, field, wall, logical, device_id)
    );
    CREATE TABLE tag (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      normalized_name TEXT NOT NULL,
      display_name TEXT NOT NULL,
      UNIQUE(group_id, kind, normalized_name)
    );
    CREATE TABLE album (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      name TEXT NOT NULL,
      kind TEXT NOT NULL
    );
    CREATE TABLE place (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      name TEXT NOT NULL,
      latitude REAL,
      longitude REAL
    );
    CREATE TABLE folder (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      name TEXT NOT NULL,
      parent_id TEXT
    );
    CREATE TABLE membership (
      item_id TEXT NOT NULL,
      set_name TEXT NOT NULL,
      element_id TEXT NOT NULL,
      add_tag TEXT NOT NULL,
      removed INTEGER NOT NULL,
      region_json TEXT,
      PRIMARY KEY (item_id, set_name, element_id, add_tag)
    );
    CREATE INDEX membership_element ON membership(set_name, element_id, removed, item_id);
    CREATE INDEX membership_item ON membership(item_id, set_name, removed);
    CREATE TABLE suggested_tag (
      item_id TEXT NOT NULL,
      normalized_name TEXT NOT NULL,
      display_name TEXT NOT NULL,
      accepted INTEGER NOT NULL,
      PRIMARY KEY (item_id, normalized_name)
    );
    CREATE TABLE saved_search (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      name TEXT NOT NULL,
      query_json TEXT NOT NULL
    );
    CREATE VIRTUAL TABLE item_fts USING fts5(body, tokenize = 'unicode61 remove_diacritics 1');
    CREATE VIRTUAL TABLE item_date_rt USING rtree(id, dmin, dmax);
    """
}
