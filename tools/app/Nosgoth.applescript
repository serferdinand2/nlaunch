-- Nosgoth.app: shows progress while tools/app/launch.sh starts Steam, the mod update and the game
on run
	set root to (POSIX path of (path to home folder)) & "Games/Nosgoth"
	set cdRoot to "cd " & quoted form of root & " && "
	set progress total steps to -1
	set progress description to "Starting Nosgoth"
	set progress additional description to "Getting ready…"
	try
		set p to do shell script cdRoot & "{ /bin/bash tools/app/launch.sh > /dev/null 2>&1 & echo $!; }"
	on error msg
		display dialog "Nosgoth can't be started: " & msg buttons {"OK"} default button 1 with icon stop with title "Nosgoth"
		return
	end try
	try
		repeat while (do shell script "kill -0 " & p & " 2>/dev/null && echo yes || echo no") is "yes"
			set progress additional description to (do shell script cdRoot & "cat logs/app-status.txt 2>/dev/null || true")
			delay 1
		end repeat
	on error number -128
		do shell script "kill " & p & " 2>/dev/null || true"
		return
	end try
	set r to do shell script cdRoot & "cat logs/app-result.txt 2>/dev/null || echo 'Nosgoth did not start.'"
	if r is not "ok" and r is not "stopped" then
		set b to button returned of (display dialog r buttons {"Show log", "OK"} default button "OK" with icon caution with title "Nosgoth")
		if b is "Show log" then do shell script cdRoot & "open -t logs/app.log"
	end if
end run
