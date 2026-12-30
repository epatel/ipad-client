-- Lets Xcode install and start the app on the connected iPad. Used by `make device`.
-- The command line tools can't install on iPadOS 16, but Xcode itself can.
on run {xcodePath, projectPath}
	with timeout of 300 seconds
		using terms from application id "com.apple.dt.Xcode" -- its name can have a version in it
			tell application xcodePath
				open (POSIX file projectPath)
				set appProject to workspace document "ClaudeDraw.xcodeproj"
				repeat 60 times
					if loaded of appProject then exit repeat
					delay 1
				end repeat
				set theIpad to missing value
				repeat with candidate in run destinations of appProject
					set candidateName to name of candidate
					if platform of candidate is "iphoneos" and candidateName contains "iPad" and candidateName does not contain "Designed for" then set theIpad to contents of candidate
				end repeat
				if theIpad is missing value then error "No iPad found. Connect it by USB, unlock it and trust this Mac."
				set active run destination of appProject to theIpad
				-- Otherwise Xcode asks whether to replace the app that is running, and waits for an answer.
				stop appProject
				repeat 20 times
					set lastResult to last scheme action result of appProject
					if lastResult is missing value or completed of lastResult then exit repeat
					delay 0.5
				end repeat
				set runResult to run appProject
				repeat 240 times
					if completed of runResult or (status of runResult as text) is "running" then exit repeat
					delay 1
				end repeat
				if (status of runResult as text) is not "running" then error "Xcode could not start the app: see its window."
				return "ClaudeDraw is installed and running on " & name of theIpad
			end tell
		end using terms from
	end timeout
end run
