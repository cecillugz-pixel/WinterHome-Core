# v0.9.49 NPC dialogue lifecycle

Remove client timer-based story refresh and server story session TTL. Existing lifecycle tick checks connected player, death, NPC identity/lease and distance; unchanged dialogue is not recomputed. Mainline writes and configuration changes mark live sessions dirty; only semantic changes are pushed. Action acknowledgements are request-specific and cannot roll back newer pushes. Keep commercial tickets and existing action checks. Legacy refresh remains accepted. No Steam publication or native game verification in this change.
