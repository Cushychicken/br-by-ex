# Nothing previously sets SWUPDATE_SURICATTA_ARGS, so swupdate.sh's -u
# branch never fires and the persistent daemon never actually polls
# hawkBit. core/swupdate.c's `-u` handling requires -u to be present to
# start the suricatta subprocess at all (gated on opt_u, not on the config
# file's suricatta.enable), but the *argument* to -u is just tokenized and
# handed to suricatta's own parser as CLI overrides - a whitespace-only
# value satisfies the "-u branch fires" check below without overriding
# anything, so every real setting (url, tenant, id, targettoken, polldelay)
# stays solely in /etc/swupdate/swupdate.cfg's suricatta block.
SWUPDATE_SURICATTA_ARGS=" "
