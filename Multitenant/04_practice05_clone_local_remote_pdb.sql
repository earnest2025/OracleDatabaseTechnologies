-- #region [PRACTICE 05] Creating a PDB by Cloning from Local and Remote PDBs
-- ============================================================================
-- Script:     Multitenant/04_practice05_clone_local_remote_pdb.sql
-- Purpose:    Verify ARCHIVELOG/Local UNDO, hot-clone a local PDB (PDB2 -> PDB3),
--             and clone a remote PDB over a loopback DB link (PDB3 -> PDB4).
-- Target:     CDB1 on srv1 (Oracle 12.2.0.1.0 Enterprise Edition)
-- Privileges: 'oracle' OS user with SYSDBA connected to CDB$ROOT
-- ============================================================================

  -- #region [SECTION A] Verify/Enable ARCHIVELOG Mode and Local UNDO

    -- #region [STEP 01] Connect to srv1 as Oracle OS User & Anchor to CDB1
    -- [Run on srv1 OS shell]
    -- export ORACLE_SID=CDB1
    -- sqlplus / as sysdba
    -- #endregion

    -- #region [STEP 02] Establish SYSDBA Session in CDB$ROOT
    CONN / AS SYSDBA
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    SHOW CON_NAME
    -- #endregion

    -- #region [STEP 03] Check Current Database Logging Mode
    SELECT name, log_mode FROM v$database;
    -- Note: If LOG_MODE is already ARCHIVELOG, skip Steps 04-06 and go straight to Step 07.
    -- #endregion

    -- #region [STEP 04] Inspect Configured Archive Log Destinations
    SET LINESIZE 140
    COL name FORMAT A25
    COL value FORMAT A85
    SELECT name, value
    FROM v$system_parameter
    WHERE UPPER(name) LIKE 'LOG_ARCHIVE_DEST_%'
      AND value IS NOT NULL
      AND LOWER(value) <> 'enable';
    -- #endregion

    -- #region [STEP 05] Configure Archive Destination to Fast Recovery Area (FRA) (Run ONLY if NOARCHIVELOG)
    -- ALTER SYSTEM SET log_archive_dest_1 = 'LOCATION=USE_DB_RECOVERY_FILE_DEST' SCOPE=BOTH;
    -- #endregion

    -- #region [STEP 06] Switch CDB1 to ARCHIVELOG Mode (Run ONLY if NOARCHIVELOG)
    -- SHUTDOWN IMMEDIATE;
    -- STARTUP MOUNT;
    -- ALTER DATABASE ARCHIVELOG;
    -- ALTER DATABASE OPEN;
    -- ALTER SYSTEM SWITCH LOGFILE;
    -- SELECT name FROM v$archived_log;
    -- #endregion

    -- #region [STEP 07] Confirm LOCAL_UNDO_ENABLED Property Is TRUE
    -- Required alongside ARCHIVELOG mode to perform online hot cloning in 12cR2+.
    SELECT property_value
    FROM database_properties
    WHERE property_name = 'LOCAL_UNDO_ENABLED';
    -- Expected Output: TRUE
    -- #endregion

  -- #endregion

  -- #region [SECTION B] Create PDB3 by Cloning Local PDB2 Online

    -- #region [STEP 08] Verify Current Session Is Connected to CDB$ROOT & Audit PDB2
    SHOW CON_NAME
    COL name FORMAT A12
    SELECT name, open_mode FROM v$pdbs WHERE name IN ('PDB2', 'PDB3');
    -- Ensure PDB2 is READ WRITE. If PDB3 already exists from an earlier lab, drop it first:
    -- ALTER PLUGGABLE DATABASE pdb3 CLOSE IMMEDIATE;
    -- DROP PLUGGABLE DATABASE pdb3 INCLUDING DATAFILES;
    -- #endregion

    -- #region [STEP 09] Verify Oracle Managed Files (OMF) Destination Is Configured
    -- OMF eliminates the need for FILE_NAME_CONVERT during cloning.
    SHOW PARAMETER db_create_file_dest
    -- #endregion

    -- #region [STEP 10] Clone Local PDB2 into PDB3 Online
    -- Hot clone works while PDB2 remains READ WRITE in 12cR2+ with ARCHIVELOG and Local UNDO.
    CREATE PLUGGABLE DATABASE pdb3 FROM pdb2;
    -- #endregion

    -- #region [STEP 11] Open PDB3 in READ WRITE Mode
    ALTER PLUGGABLE DATABASE pdb3 OPEN;
    -- Optional: ALTER PLUGGABLE DATABASE pdb3 SAVE STATE;
    -- #endregion

    -- #region [STEP 12] Retrieve Newly Created PDB3 OMF Datafile Locations
    SET LINESIZE 120
    COL name FORMAT A100
    SELECT name
    FROM v$datafile
    WHERE con_id = (SELECT con_id FROM v$pdbs WHERE name = 'PDB3');
    -- #endregion

  -- #endregion

  -- #region [SECTION C] Create PDB4 by Cloning Remote PDB3 via Loopback DB Link

    -- #region [STEP 13] Ensure PDB3 Is READ WRITE, Grant Privilege & Create DB Link
    -- Triage Fix: Source PDB3 must be READ WRITE so CONTAINER=ALL propagates into PDB3 (prevents ORA-01031).
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    ALTER PLUGGABLE DATABASE pdb3 CLOSE IMMEDIATE;
    ALTER PLUGGABLE DATABASE pdb3 OPEN;

    GRANT CREATE PLUGGABLE DATABASE TO system CONTAINER=ALL;

    CREATE DATABASE LINK cdb1_link
      CONNECT TO system IDENTIFIED BY "oracle"
      USING 'CDB1';
    -- #endregion

    -- #region [STEP 14] Test Database Link Connectivity
    SELECT SYSDATE FROM DUAL@cdb1_link;
    -- #endregion

    -- #region [STEP 15] Clone Remote PDB3 into PDB4 via Database Link
    -- Drop PDB4 first if it already exists from a prior test:
    -- ALTER PLUGGABLE DATABASE pdb4 CLOSE IMMEDIATE;
    -- DROP PLUGGABLE DATABASE pdb4 INCLUDING DATAFILES;
    CREATE PLUGGABLE DATABASE pdb4 FROM pdb3@cdb1_link;
    -- #endregion

    -- #region [STEP 16] Open PDB4 in READ WRITE Mode
    ALTER PLUGGABLE DATABASE pdb4 OPEN;
    -- #endregion

    -- #region [STEP 17] Test Direct Listener Connection to PDB4 & Return to Root
    CONNECT sys/oracle@srv1:1521/PDB4.localdomain AS SYSDBA
    SHOW CON_NAME

    CONNECT / AS SYSDBA
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    SHOW CON_NAME
    -- #endregion

    -- #region [STEP 18] Security Cleanup: Close/Drop DB Link & Revoke Grant
    -- Triage Fix: COMMIT releases distributed transaction lock; PL/SQL block safely handles
    -- already-closed links after reconnect (prevents ORA-02080 and ORA-02081).
    COMMIT;

    BEGIN
      EXECUTE IMMEDIATE 'ALTER SESSION CLOSE DATABASE LINK cdb1_link';
    EXCEPTION
      WHEN OTHERS THEN NULL;
    END;
    /

    DROP DATABASE LINK cdb1_link;
    REVOKE CREATE PLUGGABLE DATABASE FROM system CONTAINER=ALL;
    -- #endregion

  -- #endregion

  -- #region [SECTION D] Optional Lab Teardown (Keep PDB3 if Needed for Script 05)
    -- Uncomment below to drop PDB4 after verifying the clone:
    -- ALTER PLUGGABLE DATABASE pdb4 CLOSE IMMEDIATE;
    -- DROP PLUGGABLE DATABASE pdb4 INCLUDING DATAFILES;

    COL name FORMAT A12
    SELECT name, open_mode FROM v$pdbs ORDER BY 1;
  -- #endregion

-- #endregion
