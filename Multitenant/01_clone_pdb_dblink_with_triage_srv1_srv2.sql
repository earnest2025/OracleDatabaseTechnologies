-- #region [PRACTICE] Provision CDB2 (srv2) & Remote Clone PDB3 (srv1/CDB1) -> PDB4 (srv2/CDB2)

  -- ====================================================================================
  -- TOPOLOGY & PRIVILEGE SUMMARY:
  --   * Source Server / CDB / PDB : srv1 -> CDB1 -> PDB3 (ARCHIVELOG + LOCAL UNDO + READ WRITE)
  --   * Target Server / CDB / PDB : srv2 -> CDB2 -> PDB4 (Cloned via DB Link CDB1_LINK)
  --   * OS Privileges Required    : 'oracle' OS user (member of dba/oinstall) on srv1 & srv2
  --   * DB Privileges Required    : SYSDBA in CDB$ROOT on CDB1 and CDB2
  -- ====================================================================================

  -- #region [TASK 0] [RUN ON TARGET: srv2] Provision CDB2 & Configure TNS Alias to CDB1
  -- Because srv2 currently runs non-CDB ORADB, run these OS commands as 'oracle' on srv2 first:
  /*
  export ORACLE_SID=ORADB
  sqlplus / as sysdba <<< "SHUTDOWN IMMEDIATE;"

  # Optional: Delete ORADB if VM RAM/disk is limited (skip if keeping ORADB cold):
  # dbca -silent -deleteDatabase -sourceDB ORADB

  # Create CDB2 silently with Local Undo, Archiving, and OMF enabled:
  dbca -silent -createDatabase \
  -templateName General_Purpose.dbc \
  -gdbname CDB2.localdomain \
  -sid CDB2 \
  -createAsContainerDatabase true \
  -numberOfPDBs 0 \
  -useLocalUndoForPDBs true \
  -enableArchive true \
  -recoveryAreaDestination /u01/app/oracle/fast_recovery_area \
  -recoveryAreaSize 10240 \
  -storageType FS \
  -datafileDestination /u01/app/oracle/oradata \
  -characterSet AL32UTF8 \
  -memoryPercentage 40 \
  -emConfiguration NONE \
  -sysPassword oracle \
  -systemPassword oracle

  # Ensure CDB1 TNS entry exists on srv2:
  TNS_FILE="${TNS_ADMIN:-$ORACLE_HOME/network/admin}/tnsnames.ora"
  grep -q "^CDB1 =" "$TNS_FILE" || cat >> "$TNS_FILE" << "EOF"

CDB1 =
  (DESCRIPTION =
    (ADDRESS = (PROTOCOL = TCP)(HOST = srv1)(PORT = 1521))
    (CONNECT_DATA =
      (SERVER = DEDICATED)
      (SERVICE_NAME = CDB1.localdomain)
    )
  )
EOF

  tnsping CDB1
  */
  -- #endregion

  -- #region [TASK 1] [RUN ON SOURCE: srv1 / CDB1] Pre-Flight Audit: ARCHIVELOG, LOCAL UNDO & Privileges
  -- Why: Online remote cloning requires ARCHIVELOG + LOCAL UNDO on source CDB1.
  CONN / AS SYSDBA
  ALTER SESSION SET CONTAINER = CDB$ROOT;

  SELECT log_mode FROM v$database;
  -- Must be ARCHIVELOG. If NOARCHIVELOG, run:
  -- SHUTDOWN IMMEDIATE; STARTUP MOUNT; ALTER DATABASE ARCHIVELOG; ALTER DATABASE OPEN;

  SELECT property_value FROM database_properties WHERE property_name = 'LOCAL_UNDO_ENABLED';
  -- Must be TRUE.

  COL grantee FOR A20
  COL privilege FOR A30
  SELECT con_id, grantee, privilege, common
  FROM cdb_sys_privs
  WHERE grantee = 'SYSTEM'
    AND privilege = 'CREATE PLUGGABLE DATABASE';
  -- #endregion

  -- #region [TASK 2] [RUN ON SOURCE: srv1 / CDB1] Audit PDB3 Open Mode
  ALTER SESSION SET CONTAINER = CDB$ROOT;

  COL name FOR A20
  SELECT con_id, name, open_mode
  FROM v$pdbs
  WHERE name = 'PDB3';
  -- #endregion

  -- #region [TASK 3] [RUN ON SOURCE: srv1 / CDB1] Ensure PDB3 is READ WRITE & Grant Common Privilege
  -- Why: PDB3 must be READ WRITE so CONTAINER=ALL propagates CREATE PLUGGABLE DATABASE into PDB3.
  ALTER PLUGGABLE DATABASE pdb3 CLOSE IMMEDIATE;
  ALTER PLUGGABLE DATABASE pdb3 OPEN READ WRITE;

  GRANT CREATE PLUGGABLE DATABASE TO system CONTAINER=ALL;

  -- Confirm privilege appears for both CDB$ROOT (CON_ID=1) and PDB3:
  SELECT con_id, grantee, privilege, common
  FROM cdb_sys_privs
  WHERE grantee = 'SYSTEM'
    AND privilege = 'CREATE PLUGGABLE DATABASE'
  ORDER BY con_id;
  -- #endregion

  -- #region [TASK 4] [RUN ON TARGET: srv2 / CDB2] Create CDB1_LINK, Clone PDB4, Save State & Test Connections

    -- 1. Create Database Link (CDB1_LINK) in CDB2 Root Pointing to Source CDB1
    CONN / AS SYSDBA
    ALTER SESSION SET CONTAINER = CDB$ROOT;

    -- Ensure OMF is set at session/system level if not already configured:
    ALTER SYSTEM SET db_create_file_dest = '/u01/app/oracle/oradata' SCOPE=BOTH;

    CREATE DATABASE LINK cdb1_link
      CONNECT TO system IDENTIFIED BY "oracle"
      USING 'CDB1';

    -- Verify DB Link connectivity to CDB1:
    SELECT SYSDATE FROM DUAL@cdb1_link;

    -- 2. Clone PDB4 from Remote Source PDB3@CDB1_LINK, Open READ WRITE, and Save State
    CREATE PLUGGABLE DATABASE pdb4 FROM pdb3@cdb1_link;
    ALTER PLUGGABLE DATABASE pdb4 OPEN READ WRITE;
    ALTER PLUGGABLE DATABASE pdb4 SAVE STATE;

    COL con_name FOR A20
    COL instance_name FOR A20
    SELECT con_name, instance_name, state
    FROM dba_pdb_saved_states
    WHERE con_name = 'PDB4';

    -- 3. Verify Listener Registration for Service PDB4 on srv2
    HOST lsnrctl status | grep -i pdb4

    -- 4. Connection Method A: Internal Session Container Switch (No Oracle Net Hop)
    ALTER SESSION SET CONTAINER = pdb4;
    SHOW CON_NAME
    SELECT SYS_CONTEXT('USERENV', 'CON_NAME') AS current_pdb, open_mode FROM v$pdbs;

    -- Identify local non-Oracle-maintained users inherited from PDB3 for local user test:
    COL username FOR A25
    SELECT username, account_status FROM dba_users WHERE oracle_maintained = 'N';

    -- 5. Connection Method B: Easy Connect (EZCONNECT) Syntax (Includes .localdomain)
    CONN system/oracle@//srv2:1521/pdb4.localdomain
    SHOW CON_NAME

    -- 6. Connection Method C: Local Naming via TNS Alias (tnsnames.ora - Idempotent Append)
    HOST bash -c 'TNS_FILE="${TNS_ADMIN:-$ORACLE_HOME/network/admin}/tnsnames.ora"; grep -q "^PDB4 =" "$TNS_FILE" || cat >> "$TNS_FILE" << "EOF"

PDB4 =
  (DESCRIPTION =
    (ADDRESS = (PROTOCOL = TCP)(HOST = srv2)(PORT = 1521))
    (CONNECT_DATA =
      (SERVER = DEDICATED)
      (SERVICE_NAME = pdb4.localdomain)
    )
  )
EOF'

    HOST tnsping pdb4
    CONN system/oracle@pdb4
    SHOW CON_NAME

    -- 7. Connection Method D: Full Inline Connect Descriptor (TNS-Less / Script-Safe)
    CONN system/oracle@"(DESCRIPTION=(ADDRESS=(PROTOCOL=TCP)(HOST=srv2)(PORT=1521))(CONNECT_DATA=(SERVICE_NAME=pdb4.localdomain)))"
    SHOW CON_NAME

    -- 8. Connection Method E: Local PDB User Connection (Replace <local_pdb_user>/<pwd> from Step 4 if present)
    -- CONN <local_pdb_user>/<password>@pdb4
    -- SHOW CON_NAME
    -- SHOW USER

    -- Return to CDB2 Root as SYSDBA for Cleanup:
    CONN / AS SYSDBA
    ALTER SESSION SET CONTAINER = CDB$ROOT;

  -- #endregion

  -- #region [TASK 5] Security Cleanup & Optional Lab Teardown (Target CDB2 & Source CDB1)
  -- [RUN ON TARGET: srv2 / CDB2] Commit any open distributed txn before closing link (prevents ORA-02080):
  CONN / AS SYSDBA
  ALTER SESSION SET CONTAINER = CDB$ROOT;
  COMMIT;

  -- Close link if still open in current session, then drop:
  BEGIN
    EXECUTE IMMEDIATE 'ALTER SESSION CLOSE DATABASE LINK cdb1_link';
  EXCEPTION
    WHEN OTHERS THEN NULL;
  END;
  /

  DROP DATABASE LINK cdb1_link;

  -- Optional: Uncomment below ONLY when ready to drop PDB4 and reset CDB2:
  -- ALTER PLUGGABLE DATABASE pdb4 DISCARD STATE;
  -- ALTER PLUGGABLE DATABASE pdb4 CLOSE IMMEDIATE;
  -- DROP PLUGGABLE DATABASE pdb4 INCLUDING DATAFILES;

  -- [RUN ON SOURCE: srv1 / CDB1] Revoke elevated common privilege from SYSTEM:
  CONN sys/oracle@CDB1 AS SYSDBA
  REVOKE CREATE PLUGGABLE DATABASE FROM system CONTAINER=ALL;
  -- #endregion

-- #endregion
