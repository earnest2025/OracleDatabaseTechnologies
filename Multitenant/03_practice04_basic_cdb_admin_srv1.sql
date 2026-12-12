-- #region [PRACTICE 04] Performing Basic CDB Administration Tasks
-- ============================================================================
-- Script:     Multitenant/03_practice04_basic_cdb_admin_srv1.sql
-- Purpose:    PDB state control, SAVE/DISCARD STATE, CDB vs PDB parameters,
--             renaming a PDB global name, and querying CDB_*/V$ dictionary views.
-- Target:     CDB1 on srv1 (Oracle 12.2.0.1.0 Enterprise Edition)
-- Privileges: 'oracle' OS user with SYSDBA connected to CDB$ROOT
-- ============================================================================

  -- #region [SECTION A] Change State of a Specific PDB from CDB$ROOT

    -- #region [STEP 01] Connect to srv1 as Oracle OS User & Anchor to CDB1
    -- [Run on srv1 OS shell]
    -- export ORACLE_SID=CDB1
    -- sqlplus / as sysdba
    -- #endregion

    -- #region [STEP 02] Establish SYSDBA Session in CDB$ROOT
    CONN / AS SYSDBA
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    -- #endregion

    -- #region [STEP 03] Verify Database Is a Container Database (CDB)
    SELECT name, cdb FROM v$database;
    -- #endregion

    -- #region [STEP 04] Verify Current Session Is Connected to CDB$ROOT (CON_ID = 1)
    SHOW CON_ID CON_NAME
    -- #endregion

    -- #region [STEP 05] Check Current Open Mode of PDB1
    SELECT open_mode FROM v$pdbs WHERE name = 'PDB1';
    -- #endregion

    -- #region [STEP 06] Close PDB1 Cleanly from CDB$ROOT
    ALTER PLUGGABLE DATABASE pdb1 CLOSE IMMEDIATE;
    -- #endregion

    -- #region [STEP 07] Verify PDB1 Is in MOUNTED (Closed) State
    SELECT open_mode FROM v$pdbs WHERE name = 'PDB1';
    -- #endregion

    -- #region [STEP 08] Open PDB1 in READ WRITE Mode
    -- Either command below achieves the same result; execute one:
    ALTER PLUGGABLE DATABASE pdb1 OPEN;
    -- STARTUP PLUGGABLE DATABASE pdb1
    -- #endregion

  -- #endregion

  -- #region [SECTION B] Change State of All PDBs Simultaneously

    -- #region [STEP 09] Close All User-Created PDBs in One Statement
    ALTER PLUGGABLE DATABASE ALL CLOSE IMMEDIATE;
    -- #endregion

    -- #region [STEP 10] Verify All User PDBs Are MOUNTED (PDB$SEED Remains READ ONLY)
    COL name FORMAT A12
    SELECT name, open_mode FROM v$pdbs ORDER BY 1;
    -- #endregion

    -- #region [STEP 11] Open All User-Created PDBs in One Statement
    ALTER PLUGGABLE DATABASE ALL OPEN;
    -- #endregion

  -- #endregion

  -- #region [SECTION C] Shut Down and Start Up the Entire CDB

    -- #region [STEP 12] Shut Down Entire CDB Instance Cleanly
    SHUTDOWN IMMEDIATE;
    -- #endregion

    -- #region [STEP 13] Start Up Entire CDB Instance
    STARTUP OPEN;
    -- #endregion

    -- #region [STEP 14] Verify Default Post-Startup State of All PDBs (MOUNTED)
    SELECT name, open_mode FROM v$pdbs ORDER BY 1;
    -- #endregion

  -- #endregion

  -- #region [SECTION D] Configure Persistent PDB Restart States (SAVE STATE)

    -- #region [STEP 15] Open All PDBs
    ALTER PLUGGABLE DATABASE ALL OPEN;
    -- #endregion

    -- #region [STEP 16] Save Current Open State of All PDBs Across CDB Restarts
    ALTER PLUGGABLE DATABASE ALL SAVE STATE;
    -- #endregion

    -- #region [STEP 17] Verify Saved PDB States in CDB_PDB_SAVED_STATES
    COL con_name FORMAT A12
    SELECT con_name, state FROM cdb_pdb_saved_states;
    -- #endregion

    -- #region [STEP 18] Bounce CDB to Confirm PDBs Reopen Automatically
    SHUTDOWN IMMEDIATE;
    STARTUP OPEN;
    SELECT name, open_mode FROM v$pdbs ORDER BY 1;
    -- #endregion

  -- #endregion

  -- #region [SECTION E] Change State of a Specific PDB from Within That PDB

    -- #region [STEP 19] Switch Session Container to PDB1
    ALTER SESSION SET CONTAINER = pdb1;
    -- #endregion

    -- #region [STEP 20] Verify Current Container Is PDB1
    SHOW CON_ID CON_NAME
    -- #endregion

    -- #region [STEP 21] Shut Down and Start Up PDB1 Locally
    -- Best Practice: Prefer ALTER PLUGGABLE DATABASE from CDB$ROOT to avoid accidentally shutting down CDB$ROOT.
    SHUTDOWN IMMEDIATE;
    STARTUP OPEN;
    -- #endregion

    -- #region [STEP 22] Switch Session Container Back to CDB$ROOT
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    -- #endregion

  -- #endregion

  -- #region [SECTION F] Attempt Modifying a Non-PDB-Modifiable Parameter

    -- #region [STEP 23] Check ISPDB_MODIFIABLE Flag for DB_RECOVERY_FILE_DEST_SIZE
    COL value FORMAT A15
    SELECT value, ispdb_modifiable
    FROM v$system_parameter
    WHERE name = 'db_recovery_file_dest_size';
    -- #endregion

    -- #region [STEP 24] Expected Failure Test: Modify Parameter Inside PDB1 (ORA-65040)
    -- Fails with ORA-65040 because ISPDB_MODIFIABLE = FALSE.
    ALTER SESSION SET CONTAINER = pdb1;
    SELECT value FROM v$system_parameter WHERE name = 'db_recovery_file_dest_size';
    ALTER SYSTEM SET db_recovery_file_dest_size = 10903094248;
    -- #endregion

    -- #region [STEP 25] Modify DB_RECOVERY_FILE_DEST_SIZE at CDB$ROOT Level
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    ALTER SYSTEM SET db_recovery_file_dest_size = 10903094248 SCOPE=BOTH;
    -- #endregion

    -- #region [STEP 26] Confirm Inherited Parameter Value Inside PDB1
    ALTER SESSION SET CONTAINER = pdb1;
    SELECT value FROM v$system_parameter WHERE name = 'db_recovery_file_dest_size';
    -- #endregion

    -- #region [STEP 27] Return Session Container to CDB$ROOT
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    -- #endregion

  -- #endregion

  -- #region [SECTION G] Modify a PDB-Modifiable Parameter

    -- #region [STEP 28] Check ISPDB_MODIFIABLE Flag for DDL_LOCK_TIMEOUT
    COL value FORMAT A15
    SELECT value, ispdb_modifiable
    FROM v$system_parameter
    WHERE name = 'ddl_lock_timeout';
    -- #endregion

    -- #region [STEP 29] Modify DDL_LOCK_TIMEOUT Specifically Inside PDB1
    ALTER SESSION SET CONTAINER = pdb1;
    ALTER SYSTEM SET ddl_lock_timeout = 12;
    -- #endregion

    -- #region [STEP 30] Compare Container-Specific Parameter Values from CDB$ROOT
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    COL name FORMAT A20
    SELECT con_id, name, value
    FROM v$system_parameter
    WHERE name = 'ddl_lock_timeout';
    -- #endregion

  -- #endregion

  -- #region [SECTION H] Provision Temporary PDB from PDB$SEED for Rename Exercise

    -- #region [STEP 31] Create and Open PDB_TEST from PDB$SEED
    CREATE PLUGGABLE DATABASE pdb_test
      ADMIN USER pdbtestadmin IDENTIFIED BY "oracle";
    ALTER PLUGGABLE DATABASE pdb_test OPEN;
    -- #endregion

  -- #endregion

  -- #region [SECTION I] Change the Global Database Name of a PDB

    -- #region [STEP 32] Reopen PDB_TEST in RESTRICTED Mode (Required Prerequisite)
    ALTER PLUGGABLE DATABASE pdb_test CLOSE IMMEDIATE;
    ALTER PLUGGABLE DATABASE pdb_test OPEN RESTRICTED;
    SELECT con_id, name, open_mode, restricted FROM v$pdbs WHERE name = 'PDB_TEST';
    -- #endregion

    -- #region [STEP 33] Rename Global Database Name from PDB_TEST to PDB_RENAMED and Reopen Normally
    -- Using PDB_RENAMED avoids ORA-65012 collision with existing PDB3 in CDB1.
    ALTER SESSION SET CONTAINER = pdb_test;
    ALTER PLUGGABLE DATABASE pdb_test RENAME GLOBAL_NAME TO pdb_renamed;
    SELECT con_id, name, open_mode, restricted FROM v$pdbs WHERE name = 'PDB_RENAMED';

    ALTER PLUGGABLE DATABASE pdb_renamed CLOSE IMMEDIATE;
    ALTER PLUGGABLE DATABASE pdb_renamed OPEN;
    SELECT con_id, name, open_mode, restricted FROM v$pdbs WHERE name = 'PDB_RENAMED';
    -- #endregion

    -- #region [STEP 34] Test Direct Listener Connection to Renamed PDB_RENAMED
    -- Connects using the PDB local admin created in Step 31:
    CONN pdbtestadmin/oracle@//srv1:1521/pdb_renamed.localdomain
    SHOW CON_NAME
    -- #endregion

  -- #endregion

  -- #region [SECTION J] Clean Up Temporary Renamed PDB & Reset Lab Parameters

    -- #region [STEP 35] Reconnect as SYSDBA, Drop Temporary PDB_RENAMED & Reset DDL_LOCK_TIMEOUT
    CONN / AS SYSDBA
    ALTER SESSION SET CONTAINER = CDB$ROOT;

    ALTER PLUGGABLE DATABASE pdb_renamed CLOSE IMMEDIATE;
    DROP PLUGGABLE DATABASE pdb_renamed INCLUDING DATAFILES;

    -- Reset PDB1's DDL_LOCK_TIMEOUT back to CDB default:
    ALTER SESSION SET CONTAINER = pdb1;
    ALTER SYSTEM RESET ddl_lock_timeout;
    ALTER SESSION SET CONTAINER = CDB$ROOT;

    COL name FORMAT A12
    SELECT name, con_id, open_mode, restricted FROM v$pdbs ORDER BY 1;
    -- #endregion

  -- #endregion

  -- #region [SECTION K] Explore CDB Tablespaces and Datafiles (CDB_* Views)

    -- #region [STEP 36] Ensure Session Is Connected to CDB$ROOT
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    -- #endregion

    -- #region [STEP 37] Query Default Permanent and Temporary Tablespace Properties
    COL property_name FORMAT A30
    COL property_value FORMAT A25
    SELECT property_name, property_value
    FROM database_properties
    WHERE property_name LIKE 'DEFAULT_%TABLE%';
    -- #endregion

    -- #region [STEP 38] Query All Tablespaces Across CDB1 Using CDB_TABLESPACES and CDB_PDBS
    -- Note: PDB$SEED (CON_ID = 2) appears with NULL PDB_NAME because CDB_PDBS excludes PDB$SEED.
    COL pdb_name FORMAT A12
    SELECT t.tablespace_name, t.con_id, p.pdb_name
    FROM cdb_tablespaces t, cdb_pdbs p
    WHERE t.con_id = p.con_id (+)
    ORDER BY 2, 1;
    -- #endregion

    -- #region [STEP 39] View All CDB Datafiles via CDB_DATA_FILES
    -- Excludes PDB$SEED (CON_ID = 2); EXCLUDE_SEED_CDB_VIEW parameter is obsolete in 12.2+.
    COL file_name FORMAT A55
    COL tablespace_name FORMAT A15
    COL file_id FORMAT 9999
    COL con_id FORMAT 999
    SELECT file_name, tablespace_name, file_id, con_id
    FROM cdb_data_files
    ORDER BY con_id;
    -- #endregion

    -- #region [STEP 40] View Root-Only Datafiles via DBA_DATA_FILES
    -- Returns only CDB$ROOT datafiles because the current session container is CDB$ROOT.
    SELECT file_name, tablespace_name, file_id
