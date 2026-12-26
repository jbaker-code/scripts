#!/bin/bash

LOCAL_FOLDER="/Users/jason/Documents/code/claude/dropbox"
REMOTE="jbnewdreamhost@onejasonforsale.com:~/bakercode.org/stuff/dropbox"



while true; do
	echo "Sycing.."
	my_rsync "${LOCAL_FOLDER}/" "${REMOTE}/"
	echo "Sleeping for 600 sec.."
	sleep 600
done