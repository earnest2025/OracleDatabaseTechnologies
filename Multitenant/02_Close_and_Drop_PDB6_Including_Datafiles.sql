-- #region [Drop PDB6 Including Datafiles]
-- ============================================================================
-- Script:     Multitenant/02_close_drop_pdb6_including_datafiles.sql
-- Purpose:    Safely audit, close, drop, and verify removal of PDB6
-- Target:     CDB1 on srv1 (Oracle 12.2.0.1.0 Enterprise Edition)
-- Privileges: 'oracle' OS user with SYSDBA connected to CDB$ROOT
-- ============================================================================

-- #region [MASTER] Drop PDB6 Including Datafiles (All Steps)

  -- #region [STEP 0] Lab Setup: Provision Disposable PDB6 (Run ONLY if PDB6 does not exist)
  -- Why: Prevents accidentally dropping baseline containers (PDB2 / PDB3) during lab drills.
  CONN / AS SYSDBA
  ALTER SESSION SET CONTAINER = CDB$ROOT;
  SHOW CON_NAME

  -- Uncomment the 2 lines below to create a throwaway PDB6 from PDB2 before testing drop:
  -- CREATE PLUGGABLE DATABASE pdb6 FROM pdb2;
  -- ALTER PLUGGABLE DATABASE pdb6 OPEN READ WRITE;
  -- #endregion

  -- #region [STEP 1] Pre-Drop Audit: Container Context, Open Mode, Active Sessions & Datafiles
  CONN / AS SYSDBA
  ALTER SESSION SET CONTAINER = CDB$ROOT;
  SHOW CON_NAME

  SET LINESIZE 140
  COLUMN name FORMAT A15
  COLUMN open_mode FORMAT A15
  COLUMN con_name FORMAT A15
  COLUMN state FORMAT A15
  COLUMN file_name FORMAT A75
  COLUMN username FORMAT A20
  COLUMN program FORMAT A35

  -- 1. Confirm PDB6 exists and inspect open mode & saved startup state:
  SELECT con_id, name, open_mode FROM v$pdbs WHERE name = 'PDB6';
  SELECT con_name, state FROM dba_pdb_saved_states WHERE con_name = 'PDB6';

  -- 2. Audit active user sessions connected to PDB6 before forcing shutdown:
  SELECT s.sid, s.serial#, s.username, s.program
  FROM v$session s
  JOIN v$pdbs p ON s.con_id = p.con_id
  WHERE p.name = 'PDB6'
    AND s.type = 'USER';

  -- 3. Record physical datafile & tempfile paths for post-drop OS verification:
  SELECT file_name FROM cdb_data_files WHERE con_id = (SELECT con_id FROM v$pdbs WHERE name = 'PDB6')
  UNION ALL
  SELECT file_name FROM cdb_temp_files WHERE con_id = (SELECT con_id FROM v$pdbs WHERE name = 'PDB6');

  -- DATA PRESERVATION REMINDER (Production Best Practice):
  -- Before dropping a non-throwaway PDB, take a final RMAN archival backup from OS prompt:
  
    -- #region [STEP 1] Data Preservation & RMAN Recovery Validation Gate
  -- Why: Verifies the final archival backup is intact and free of block corruption
  --      BEFORE permanently destroying PDB6's physical datafiles on disk.
  -- Run these RMAN commands from the Linux OS prompt as 'oracle' (or via HOST):

  HOST rman target / <<< "BACKUP PLUGGABLE DATABASE pdb6 PLUS ARCHIVELOG NOT BACKED UP TAG 'FINAL_DECOM_PDB6';"

  -- Validate backup integrity and restore readiness (reads backup pieces without overwriting live files):
  HOST rman target / <<< "RESTORE PLUGGABLE DATABASE pdb6 VALIDATE CHECK LOGICAL;"

  -- Confirm the tagged backup appears in the RMAN repository:
  HOST rman target / <<< "LIST BACKUP SUMMARY TAG 'FINAL_DECOM_PDB6';"
  -- #endregion
-- #endregion
  

  -- #region [STEP 2] Close PDB6 Cleanly to MOUNTED State
  -- Note: In Oracle RAC environments, append INSTANCES=ALL (CLOSE IMMEDIATE INSTANCES=ALL).
  ALTER PLUGGABLE DATABASE pdb6 CLOSE IMMEDIATE;

  SELECT name, open_mode FROM v$pdbs WHERE name = 'PDB6';
  -- Expected Output: PDB6 | MOUNTED
  -- #endregion

  -- #region [STEP 3] Drop PDB6 and Delete OS Datafiles
  DROP PLUGGABLE DATABASE pdb6 INCLUDING DATAFILES;
  -- #endregion

  -- #region [STEP 4] Post-Drop Verification: Confirm Complete Removal
  SELECT name, open_mode FROM v$pdbs WHERE name = 'PDB6';
  SELECT con_name, state FROM dba_pdb_saved_states WHERE con_name = 'PDB6';
  SELECT pdb_name, status FROM dba_pdbs WHERE pdb_name = 'PDB6';
  -- Expected Output for all 3 queries: no rows selected
  -- #endregion

-- #endregion
