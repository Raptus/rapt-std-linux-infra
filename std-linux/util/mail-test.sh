#!/bin/bash

if test -z "$1"
then
    echo "Usage: $0 <recipient>"
    exit 1
fi

MAILTO="$1"
MAILFROM="root@`hostname`"
SUBJECT="This is a test mail. Please ignore it"

(
  echo "To: $MAILTO"
  echo "From: $MAILFROM"
  echo "Subject: $SUBJECT"
  echo ""

  echo "This mail has been sent to you in order to test your mail system functionality."
  echo
  echo "Hostmaster"
  echo
  echo
) 2>&1 | /usr/sbin/sendmail -f "$MAILFROM" -t
exit 0

# eof
