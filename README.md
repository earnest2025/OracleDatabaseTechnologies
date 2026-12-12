# Oracle Database Technologies — Enterprise Runbooks & Automation

> **DISCLAIMER:** All scripts, runbooks, and documentation in this repository are provided **strictly for educational and training lab purposes only**. I am **not responsible or liable for any data loss, system downtime, service disruption, or damages whatsoever** resulting from the use, misuse, or execution of any material found in this repository. Always test thoroughly in an isolated non-production environment and ensure verified backups are in place before executing any database operations.

Hands-on Standard Operating Procedures (SOPs), SQL/PL*SQL runbooks, and Python/Bash automation scripts for enterprise Oracle Database administration.

## Repository Structure
* **`Multitenant/`** — Container Database (CDB) and Pluggable Database (PDB) lifecycle operations, cloning, relocation, proxy PDBs, refreshable clones, and user/privilege governance.

## Security & Operational Standards
* All destructive operations require explicit `CDB$ROOT` verification and data preservation checks (`KEEP DATAFILES` / RMAN backups).
* Temporary database links and elevated common cloning privileges are explicitly torn down post-execution.
* Placeholder credentials are used in published scripts; never commit real passwords or wallets to version control.
