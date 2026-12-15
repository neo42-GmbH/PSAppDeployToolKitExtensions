function Add-NXTWinGetCloseProcess {
	<#
	.SYNOPSIS
	Adds the running processes of the installed application to the applications to close.
	.DESCRIPTION
	Called by the deployment hooks before the toolkit closes the applications. A process belongs to the application, if its executable is located
	- within the install location of the application or the package, including subdirectories, or
	- in the directory of the uninstaller.
	Directories shared with other software (e.g. the Windows or Program Files directory) are ignored.
	Processes without a user session are ignored as well. These are mostly services, which are stopped by the uninstaller.
	#>
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
			if (-not $adtSession.NXT.DeploymentType.IsMachinePart) { return }

			# Collect the directories of the application and whether their subdirectories are included
			[System.Collections.Generic.Dictionary[System.String, System.Boolean]]$directories = [System.Collections.Generic.Dictionary[System.String, System.Boolean]]::new([System.StringComparer]::OrdinalIgnoreCase)
			[PSADT.Types.InstalledApplication]$application = $adtSession.NXT.Detection.Application
			if ($adtSession.NXT.Detection.Enabled -and $application) {
				foreach ($uninstaller in @($application.UninstallStringFilePath, $application.QuietUninstallStringFilePath)) {
					if ([System.String]::IsNullOrWhiteSpace($uninstaller)) { continue }
					[System.String]$uninstallerPath = [System.Environment]::ExpandEnvironmentVariables($uninstaller.ToString())
					if ([System.IO.Path]::IsPathRooted($uninstallerPath)) {
						$directories[[System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($uninstallerPath)).TrimEnd('\') + '\'] = $false
					}
				}
				if ($application.InstallLocation) { $directories[$application.InstallLocation.FullName.TrimEnd('\') + '\'] = $true }
			}
			if ($adtSession.NXT.InstallLocation) { $directories[$adtSession.NXT.InstallLocation.FullName.TrimEnd('\') + '\'] = $true }

			# Ignore the Windows directory and all directories that contain a shared directory
			[System.String]$windowsDirectory = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::Windows).TrimEnd('\') + '\'
			[System.String[]]$sharedDirectories = @(
				foreach ($folder in 'Windows', 'ProgramFiles', 'ProgramFilesX86', 'CommonProgramFiles', 'CommonProgramFilesX86', 'CommonApplicationData', 'CommonDesktopDirectory', 'UserProfile') {
					if (($path = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]$folder))) { $path.TrimEnd('\') + '\' }
				}
			)
			foreach ($directory in @($directories.Keys)) {
				if ($directory.StartsWith($windowsDirectory, [System.StringComparison]::OrdinalIgnoreCase) -or
					($sharedDirectories | & { process { if ($_.StartsWith($directory, [System.StringComparison]::OrdinalIgnoreCase)) { $_ } } })
				) {
					Write-ADTLogEntry -Message "Not searching for running processes in the shared directory [$directory]." -DebugMessage
					$null = $directories.Remove($directory)
				}
			}
			if ($directories.Count -eq 0) { return }

			# Never close the deployment itself or the process that started it
			[System.Collections.Generic.HashSet[System.String]]$ignoredNames = [System.Collections.Generic.HashSet[System.String]]::new([System.StringComparer]::OrdinalIgnoreCase)
			foreach ($process in @([System.Diagnostics.Process]::GetCurrentProcess()) + @(Get-NXTParentProcess -Recurse)) {
				try { $null = $ignoredNames.Add([PSADTNXT.Extensions.NxtProcessExtensions]::GetImagePath($process)) } catch { continue }
			}
			# Keep the processes defined by the package, either by path or by name
			foreach ($closeProcess in $adtSession.NXT.CloseProcesses) { $null = $ignoredNames.Add($closeProcess.ProcessDefinition.Name) }

			foreach ($process in [System.Diagnostics.Process]::GetProcesses()) {
				if ($process.SessionId -eq 0) { continue }

				# Fails for processes that are not accessible, e.g. because they have exited
				try { [System.String]$path = [PSADTNXT.Extensions.NxtProcessExtensions]::GetImagePath($process) } catch { continue }
				if ($ignoredNames.Contains($path) -or $ignoredNames.Contains([PSADTNXT.IO.NxtPath]::GetExecutableName($path))) { continue }

				foreach ($directory in $directories.Keys) {
					if ($path.StartsWith($directory, [System.StringComparison]::OrdinalIgnoreCase) -and
						($directories[$directory] -or $path.IndexOf('\', $directory.Length) -lt 0)
					) {
						Write-ADTLogEntry -Message "Adding the running process [$path] to the applications to close."
						# Do not block the process, as this is done by file name and would also block an installer or uninstaller with the same name
						$adtSession.NXT.CloseProcesses.Add([PSADTNXT.ProcessManagement.NxtCloseProcess]@{ Name = $path; AllowBlocking = $false })
						$null = $ignoredNames.Add($path)
						break
					}
				}
			}
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
