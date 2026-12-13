-- #region [PRACTICE 06] Creating PDB by Plugging in an Unplugged PDB (XML & .pdb Archive)
-- ============================================================================
-- Script:     Multitenant/05_practice06_unplug_plug_pdb_srv1.sql
-- Purpose:    Unplug PDB3 to XML and plug in as PDB4 (NOCOPY), then unplug PDB4
--             to a compressed .pdb archive and clone as PDB5 (AS CLONE COPY).
-- Target:     CDB1 on srv1 (Oracle 12.2.0.1.0 Enterprise Edition)
-- Privileges: 'oracle' OS user with SYSDBA connected to CDB$ROOT
-- ============================================================================

  -- #region [SECTION A] Create PDB4 by Plugging in Unplugged PDB3 via XML File

    -- #region [STEP 01] Connect to CDB1 Root as SYSDBA
    -- [Run on srv1 OS shell first: export ORACLE_SID=CDB1 && sqlplus / as sysdba]
    CONN / AS SYSDBA
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    SHOW CON_NAME
    -- #endregion

    -- #region [STEP 02] Retrieve PDB3 Datafile Paths
    -- Identifies physical datafile locations before unplugging (Ensure PDB3 exists first).
    SET LINESIZE 120
    COL name FORMAT A100
    SELECT name FROM v$datafile WHERE con_id = (SELECT con_id FROM v$pdbs WHERE name = 'PDB3');
    -- #endregion

    -- #region [STEP 03] Record PDB3 GUID for Post-Plug Comparison
    -- Captures the original GUID to verify identity preservation after NOCOPY plug-in.
    SELECT guid FROM v$pdbs WHERE name = 'PDB3';
    -- #endregion

    -- #region [STEP 04] Close PDB3 Cleanly
    -- Transitions PDB3 to MOUNTED state (mandatory prerequisite for unplugging).
    ALTER PLUGGABLE DATABASE pdb3 CLOSE IMMEDIATE;
    -- #endregion

    -- #region [STEP 05] Unplug PDB3 Metadata to XML File
    -- Exports tablespace and datafile structural metadata into /home/oracle/pdb3.xml.
    ALTER PLUGGABLE DATABASE pdb3 UNPLUG INTO '/home/oracle/pdb3.xml';
    -- #endregion

    -- #region [STEP 06] Inspect Generated XML Manifest
    -- Confirms structural metadata and datafile paths inside the XML descriptor (exit with :q!).
    HOST vi /home/oracle/pdb3.xml
    -- #endregion

    -- #region [STEP 07] Verify Unplugged Status in CDB Catalog
    -- Confirms PDB3 remains registered in CDB_PDBS with STATUS = UNPLUGGED.
    COL pdb_name FORMAT A10
    SELECT pdb_name, status FROM cdb_pdbs WHERE pdb_name = 'PDB3';
    -- #endregion

    -- #region [STEP 08] Drop PDB3 While Retaining Physical Datafiles
    -- Removes PDB3 from CDB metadata while preserving datafiles on disk for PDB4.
    DROP PLUGGABLE DATABASE pdb3 KEEP DATAFILES;
    -- #endregion

    -- #region [STEP 09] Confirm PDB3 Removal from CDB Catalog
    -- Verifies PDB3 is completely dereferenced before plugging in as PDB4.
    SELECT pdb_name, status FROM cdb_pdbs WHERE pdb_name = 'PDB3';
    -- Expected Output: no rows selected
    -- #endregion

    -- #region [STEP 10] Validate Plug-In Compatibility Using DBMS_PDB
    -- Checks endianness, options, and patch compatibility against target CDB.
    SET SERVEROUTPUT ON
    DECLARE
      compatible BOOLEAN := FALSE;
    BEGIN
      compatible := DBMS_PDB.CHECK_PLUG_COMPATIBILITY(
        pdb_descr_file => '/home/oracle/pdb3.xml',
        pdb_name       => 'PDB4'
      );
      IF compatible THEN
        DBMS_OUTPUT.PUT_LINE('It is compatible');
      ELSE
        DBMS_OUTPUT.PUT_LINE('It is NOT compatible');
      END IF;
    END;
    /
    -- #endregion

    -- #region [STEP 11] Plug In PDB4 Using NOCOPY Method
    -- Reuses existing datafiles in place without duplicating disk storage.
    CREATE PLUGGABLE DATABASE pdb4 USING '/home/oracle/pdb3.xml'
      NOCOPY TEMPFILE REUSE;
    -- #endregion

    -- #region [STEP 12] Verify PDB4 Catalog Status and Initial Open Mode
    -- Confirms PDB4 is registered as NEW and currently in MOUNTED state.
    COL pdb_name FORMAT A10
    SELECT pdb_name, status FROM cdb_pdbs WHERE pdb_name = 'PDB4';
    SELECT name, open_mode FROM v$pdbs WHERE name = 'PDB4';
    -- #endregion

    -- #region [STEP 13] Open PDB4 in READ WRITE Mode
    -- Completes plug-in integration and brings PDB4 online for read/write workloads.
    ALTER PLUGGABLE DATABASE pdb4 OPEN;
    -- #endregion

    -- #region [STEP 14] Test Direct Service Connection to PDB4 & Return to Root
    -- Validates listener service registration for PDB4, then reconnects to CDB$ROOT.
    CONNECT sys/oracle@srv1:1521/PDB4.localdomain AS SYSDBA
    SHOW CON_NAME

    CONNECT / AS SYSDBA
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    SHOW CON_NAME
    -- #endregion

    -- #region [STEP 15] Verify PDB4 GUID Matches Original PDB3 GUID
    -- Confirms NOCOPY plug-in preserved the original container GUID.
    SELECT guid FROM v$pdbs WHERE name = 'PDB4';
    -- #endregion

    -- #region [STEP 16] Clean Up Temporary XML Manifest File
    -- Removes obsolete XML descriptor after successful plug-in.
    HOST rm -f /home/oracle/pdb3.xml
    -- #endregion

  -- #endregion

  -- #region [SECTION B] Create PDB5 by Plugging in Unplugged PDB4 via .pdb Archive File

    -- #region [STEP 17] Measure Total Allocated Segment Size Inside PDB4
    -- Establishes baseline storage size (MB) to compare against compressed .pdb archive.
    ALTER SESSION SET CONTAINER = pdb4;
    SELECT ROUND(SUM(bytes)/1024/1024, 2) AS space_in_mb FROM dba_segments;
    -- #endregion

    -- #region [STEP 18] Return to CDB Root and Close PDB4
    -- Transitions PDB4 to MOUNTED state prior to archiving.
    ALTER SESSION SET CONTAINER = CDB$ROOT;
    ALTER PLUGGABLE DATABASE pdb4 CLOSE IMMEDIATE;
    -- #endregion

    -- #region [STEP 19] Unplug PDB4 into Compressed .pdb Archive File
    -- Bundles XML metadata and all datafiles into a single portable archive (12.2+ feature).
    ALTER PLUGGABLE DATABASE pdb4 UNPLUG INTO '/home/oracle/pdb4.pdb';
    -- #endregion

    -- #region [STEP 20] Inspect Archive File Size on OS
    -- Verifies compression efficiency compared to Step 17 segment total.
    HOST ls -lh /home/oracle/pdb4.pdb
    -- #endregion

    -- #region [STEP 21] Expected Failure Test: Plug In Without AS CLONE (ORA-65122)
    -- Demonstrates GUID collision when unplugged source PDB4 still exists in CDB catalog.
    CREATE PLUGGABLE DATABASE pdb5 USING '/home/oracle/pdb4.pdb' COPY;
    -- #endregion

    -- #region [STEP 22] Plug In PDB5 Successfully Using AS CLONE COPY
    -- Generates a fresh GUID for PDB5 so it can coexist alongside unplugged PDB4.
    CREATE PLUGGABLE DATABASE pdb5 AS CLONE USING '/home/oracle/pdb4.pdb' COPY;
    -- #endregion

    -- #region [STEP 23] Open PDB5 in READ WRITE Mode
    -- Initializes PDB5 dictionary and opens container for read/write workloads.
    ALTER PLUGGABLE DATABASE pdb5 OPEN;
    -- #endregion

    -- #region [STEP 24] Audit Status and Open Mode of PDB4 and PDB5
    -- Confirms PDB4 remains UNPLUGGED/MOUNTED while PDB5 is NORMAL/READ WRITE.
    COL pdb_name FORMAT A10
    SELECT pdb_name, status FROM cdb_pdbs WHERE pdb_name IN ('PDB4', 'PDB5');
    SELECT name, open_mode, guid FROM v$pdbs WHERE name IN ('PDB4', 'PDB5');
    -- #endregion

    -- #region [STEP 25] Teardown Cleanup: Drop PDB4, PDB5, and Archive File
    -- Reclaims lab storage by removing temporary PDBs and /home/oracle/pdb4.pdb.
    DROP PLUGGABLE DATABASE pdb4 INCLUDING DATAFILES;
    HOST rm -f /home/oracle/pdb4.pdb

    ALTER PLUGGABLE DATABASE pdb5 CLOSE IMMEDIATE;
    DROP PLUGGABLE DATABASE pdb5 INCLUDING DATAFILES;
    -- #endregion

    -- #region [STEP 26] Restore Baseline PDB3 & Final Container Verification
    -- Recreates PDB3 from PDB2 so baseline (PDB$SEED, PDB1, PDB2, PDB3) is intact for future labs.
    CREATE PLUGGABLE DATABASE pdb3 FROM pdb2;
    ALTER PLUGGABLE DATABASE pdb3 OPEN;

    COL name FORMAT A12
    SELECT name, open_mode FROM v$pdbs ORDER BY 1;
    -- #endregion

  -- #endregion

-- #endregion
