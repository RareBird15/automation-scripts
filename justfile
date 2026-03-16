# List available recipes
default:
    @just --list

# Export Linux package lists and Windows app lists (winget + installed programs)
export-apps:
    bash backup/export-apps.sh

# Back up home directory with rsync
backup-home:
    bash backup/backup-rsync-home.sh

# Validate environment and paths used by backup scripts
check:
    bash tools/check-env.sh

# Create missing directories during environment check
check-create:
    bash tools/check-env.sh --create-missing
