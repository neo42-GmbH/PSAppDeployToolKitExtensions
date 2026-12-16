function Install-NXTApplication {
	<#
	.SYNOPSIS
	Installs an application based on the neo42 logic.
	.DESCRIPTION
	Contains all installer specific code to install and repair an application.
	.INPUTS
	System.IO.FileInfo - The path to the installer.
	.OUTPUTS
	PSADT.ProcessManagement.ProcessResult - The result of the installation process.
	.PARAMETER Target
	The path or other identifier of the installer.
	.PARAMETER ArgumentList
	The arguments to pass to the installer.
	This parameter will replace the default arguments of the defined Method.
	Be aware that arguments are automatically escaped to ensure that they are properly formatted for the process start.
	Manual escaping will be passed as a literal string to the process.
	.PARAMETER AdditionalArgumentList
	Additional arguments to pass to the installer. These are appended to ArgumentList.
	.PARAMETER Method
	The method to use for the installation.
	.PARAMETER LogFileName
	The path to the log file ending with a .log extension.
	This file will reside in the log directory of the ADT session.
	.PARAMETER NoLog
	Do not add any log arguments to the process. Use it to define the log file with the arguments instead. Cannot be combined with LogFileName. Has no effect for the MSI method, as Start-ADTMsiProcess always writes a log.
	.PARAMETER Criteria
	The application lookup criteria used to find the application in a application store.
	The resulting data is used for defaults, validation and backup mechanics.
	If the application is already installed, its display name is used for the default LogFileName.
	.PARAMETER CacheDirectory
	The directory where the package cache is located. This is used to store the uninstaller files if the NoCache parameter is not specified.
	.PARAMETER WaitForChildProcesses
	Instead of only waiting for the main application, include any child process as well.
	.PARAMETER Awaiter
	Optional awaiter objects that should be evaluated post installation.
	.PARAMETER ValidationTimeout
	The maximum time to wait after the installation until the Criteria match an application. The wait ends as soon as an application is found.
	.PARAMETER SuccessExitCodes
	The exit codes that indicate a successful installation. If the exit code of the process is in this list, the installation is considered successful.
	Defaults to the success exit codes of the active session.
	.PARAMETER RebootExitCodes
	The exit codes that indicate a reboot is required after the installation. If the exit code of the process is in this list, the installation is considered successful and a reboot is requested.
	Defaults to the reboot exit codes of the active session.
	.PARAMETER IgnoreExitCodes
	Specifies that any exit code from the installation process should be ignored and treated as a success.
	.PARAMETER ExitOnProcessFailure
	The session will be immediatly closed if the execution fails.
	.PARAMETER NoCache
	For specific methods a copy of the uninstaller will be created in the cache directory. Specify this parameter to skip this step.
	.EXAMPLE
	Install-NXTApplication -Target 'C:\Temp\test.msi' -ArgumentList '/quiet /norestart' -Method MSI

	Installs the application using the MSI method with the specified arguments.
	.EXAMPLE
	Install-NXTApplication -Target 'setup.exe' -Method Setup -AdditionalArgumentList '/silent' -LogFileName 'CustomInstall.log' -Criteria @{ Store = 'ARP'; Identifier = 'TestApp' }

	Installs the application using the Setup method with the specified additional arguments and a custom log file name. The criteria is used to find the installed application for caching purposes.
	#>
	[OutputType([PSADT.ProcessManagement.ProcessResult])]
	[CmdletBinding(DefaultParameterSetName = 'ExitCodes')]
	param (
		[Parameter(Position = 0, Mandatory)]
		[ValidateNotNullOrEmpty()]
		[Alias('Path', 'FilePath', 'FullName')]
		[System.String]
		$Target,
		[ValidateNotNull()]
		[System.String[]]
		$ArgumentList,
		[ValidateNotNull()]
		[System.String[]]
		$AdditionalArgumentList,
		[PSADTNXT.Deployment.DeploymentMethod]
		$Method = 'Setup',
		[ValidateNotNull()]
		[PSADTNXT.Application.NxtApplicationCriteria]
		$Criteria,
		[Parameter(ParameterSetName = 'ExitCodes')]
		[Parameter(ParameterSetName = 'IgnoreExitCodes')]
		[ValidateScript({ $_ -like '*.log' })]
		[System.String]
		$LogFileName,
		[Parameter(ParameterSetName = 'ExitCodesNoLog', Mandatory)]
		[Parameter(ParameterSetName = 'IgnoreExitCodesNoLog', Mandatory)]
		[System.Management.Automation.SwitchParameter]
		$NoLog,
		[ValidateScript({ [System.IO.Path]::IsPathRooted($_) })]
		[PSDefaultValue(Help = 'The package directory.')]
		[System.String]
		$CacheDirectory = (Get-ADTSession).NXT.Package.Directory.FullName,
		[System.Management.Automation.SwitchParameter]
		$WaitForChildProcesses,
		[ValidateNotNull()]
		[PSADTNXT.Deployment.INxtAwaiter[]]
		$Awaiter,
		[PSADTNXT.Attributes.NxtTimeSpanTransformation()]
		[System.TimeSpan]
		$ValidationTimeout = '00:01:00',

		[Parameter(ParameterSetName = 'ExitCodes')]
		[Parameter(ParameterSetName = 'ExitCodesNoLog')]
		[ValidateNotNull()]
		[PSDefaultValue(Help = 'The success exit codes of the active session.')]
		[System.Int32[]]
		$SuccessExitCodes = (Get-ADTSession).AppSuccessExitCodes,
		[Parameter(ParameterSetName = 'ExitCodes')]
		[Parameter(ParameterSetName = 'ExitCodesNoLog')]
		[ValidateNotNull()]
		[PSDefaultValue(Help = 'The reboot exit codes of the active session.')]
		[System.Int32[]]
		$RebootExitCodes = (Get-ADTSession).AppRebootExitCodes,
		[Parameter(ParameterSetName = 'ExitCodes')]
		[Parameter(ParameterSetName = 'ExitCodesNoLog')]
		[System.Management.Automation.SwitchParameter]
		$ExitOnProcessFailure,
		[Parameter(ParameterSetName = 'IgnoreExitCodes', Mandatory)]
		[Parameter(ParameterSetName = 'IgnoreExitCodesNoLog', Mandatory)]
		[System.Management.Automation.SwitchParameter]
		$IgnoreExitCodes,
		[System.Management.Automation.SwitchParameter]
		$NoCache
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
		[System.Collections.Hashtable]$adtConfig = Get-ADTConfig
		[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
		[System.Collections.Generic.IReadOnlyDictionary[System.String, System.Object]]$adtEnvironment = Get-ADTEnvironmentTable
	}
	process {
		try {
			[PSADT.ProcessManagement.ProcessResult]$result = $null
			[System.Text.StringBuilder]$finalArguments = [System.Text.StringBuilder]::new()
			if ($PSBoundParameters.ContainsKey('ArgumentList') -and $ArgumentList) {
				if ($ArgumentList.Length -gt 1) {
					$null = $finalArguments.Append([PSADT.ProcessManagement.CommandLineUtilities]::ArgumentListToCommandLine($ArgumentList))
				}
				else {
					$null = $finalArguments.Append($ArgumentList[0])
				}
				$null = $finalArguments.Append(' ')
			}
			if ($PSBoundParameters.ContainsKey('AdditionalArgumentList') -and $AdditionalArgumentList) {
				if ($AdditionalArgumentList.Length -gt 1) {
					$null = $finalArguments.Append([PSADT.ProcessManagement.CommandLineUtilities]::ArgumentListToCommandLine($AdditionalArgumentList))
				}
				else {
					$null = $finalArguments.Append($AdditionalArgumentList[0])
				}
				$null = $finalArguments.Append(' ')
			}

			# Append the default arguments if no arguments were provided
			if (-not $PSBoundParameters.ContainsKey('ArgumentList') -and $adtConfig['NXT']['Deployment'][$Method.ToString()]) {
				$null = $finalArguments.Insert(0, $adtConfig['NXT']['Deployment'][$Method.ToString()][$(if ($adtSession.IsSilent()) { 'SilentParams' } else { 'InstallParams' })] + ' ')
			}

			# Generate a log file name if none was provided.
			if (-not $PSBoundParameters.ContainsKey('LogFileName')) {
				[System.String]$logId = $Target.Split(
					[System.Char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar), [System.StringSplitOptions]::RemoveEmptyEntries
				)[-1]
				$LogFileName = "$logId.$($adtEnvironment.DeploymentTimestamp)_Install.log"
			}

			# Escape any invalid and whitespace characters in the log file name and build the log file path.
			$LogFileName = [PSADTNXT.Extensions.NxtStringExtensions]::ToFileNameCompatible($LogFileName, $true, '_')
			[System.IO.FileInfo]$logFile = [System.IO.Path]::Combine($adtSession.LogPath, $LogFileName)

			# The log arguments of MSI are added by Start-ADTMsiProcess
			[System.String]$logArguments = if (-not $NoLog -and $adtConfig['NXT']['Deployment'][$Method.ToString()]) {
				"$($adtConfig['NXT']['Deployment'][$Method.ToString()]['LogParams'])".Replace('%LogFile%', $logFile.FullName)
			}

			[System.Collections.Hashtable]$startSplat = Remove-ADTHashtableNullOrEmptyValues @{
				FilePath     = if ([System.IO.Path]::IsPathRooted($Target)) { $Target } else { [System.IO.Path]::Combine($adtSession.DirFiles, $Target) }
				PassThru     = $true
				ArgumentList = $finalArguments.ToString().Trim()
				ErrorAction  = if ($IgnoreExitCodes) { [System.Management.Automation.ActionPreference]::Ignore } else { [System.Management.Automation.ActionPreference]::Stop }
			}

			[System.IO.DirectoryInfo]$uninstallFileBackupDirectory = $null
			[System.Collections.Generic.List[System.IO.FileInfo]]$uninstallFiles = [System.Collections.Generic.List[System.IO.FileInfo]]::new()

			Write-ADTLogEntry -Message "Running installation process for target [$Target] with method [$Method]."
			switch ($Method) {
				([PSADTNXT.Deployment.DeploymentMethod]::Copy) {
					$NoCache = $true
					try {
						# Copy-ADTFile treats a missing destination with a dot in its name (e.g. 'Tool 2.1') as a file
						if (-not [System.IO.Directory]::Exists($Target)) { $null = [System.IO.Directory]::CreateDirectory($Target) }
						Copy-ADTFile -Path ([System.IO.Path]::Combine($adtSession.DirFiles, '*')) -Destination $Target -Recurse
						$result = [PSADT.ProcessManagement.ProcessResult]::new(0)
					}
					catch {
						$result = [PSADT.ProcessManagement.ProcessResult]::new(
							$_.Exception.HResult,
							[System.Collections.Generic.List[System.String]]::new().AsReadOnly(),
							[System.Collections.Generic.List[System.String]]::new([System.String[]]@($_.Exception.Message)).AsReadOnly(),
							[System.Collections.Generic.List[System.String]]::new([System.String[]]@($_.Exception.Message)).AsReadOnly()
						)
					}
				}
				([PSADTNXT.Deployment.DeploymentMethod]::MSI) {
					$NoCache = $true
					$result = Start-ADTMsiProcess @startSplat -IgnoreExitCodes '*' -Action Install -SkipMSIAlreadyInstalledCheck -NoDesktopRefresh -LogFileName ($LogFileName -replace '_Install\.log$', [System.String]::Empty)
				}
				([PSADTNXT.Deployment.DeploymentMethod]::AppX) {
					$startSplat['ArgumentList'] = "/Online /NoRestart /English /Add-ProvisionedAppxPackage /PackagePath:`"$($startSplat['FilePath'])`" " + $startSplat['ArgumentList']
					$startSplat['FilePath'] = [System.IO.Path]::Combine([System.Environment]::GetFolderPath('System'), 'Dism.exe')
				}
				([PSADTNXT.Deployment.DeploymentMethod]::Burn) {
					$NoCache = $true
				}
				([PSADTNXT.Deployment.DeploymentMethod]::Setup) {
					$NoCache = $true
				}
				# The default install method for every installer that has not published a result yet
				{ -not $result } {
					# Always the first argument, as other arguments may have to be the last one (e.g. /D of Nullsoft) or follow a command (e.g. DISM)
					if (-not [System.String]::IsNullOrWhiteSpace($logArguments)) {
						$startSplat['ArgumentList'] = "$logArguments $($startSplat['ArgumentList'])".Trim()
					}

					$result = Start-ADTProcess @startSplat -WindowStyle Hidden -WaitForChildProcesses:$WaitForChildProcesses -IgnoreExitCodes '*'
				}
			}

			if (-not $IgnoreExitCodes -and
				(Update-NXTDeploymentStatus -ExitCode $result.ExitCode -SuccessExitCodes $SuccessExitCodes -RebootExitCodes $RebootExitCodes -PassThru) -eq [PSADT.Module.DeploymentStatus]::Error
			) {
				if ($ExitOnProcessFailure) {
					Write-ADTLogEntry -Severity Error -Message "The installation failed with exit code [$($result.ExitCode)]. Closing the session as requested by -ExitOnProcessFailure."
					Close-ADTSession
				}
				else {
					Write-ADTLogEntry -DebugMessage -Severity Warning -Message 'The installation failed. Skipping awaiters, validation and cache.'
					return $result
				}
			}

			Wait-NXTDeploymentAwaiter -Awaiter $Awaiter

			if ($Criteria) {
				[System.DateTime]$endTime = [System.DateTime]::Now.Add($ValidationTimeout)
				while (-not ([PSADT.Types.InstalledApplication[]]$applications = @(Get-NXTApplication -Criteria $Criteria))) {
					if ($endTime -lt [System.DateTime]::Now) { break }
					Start-Sleep -Milliseconds 500
				}
				if ($applications.Length -ne 1) {
					[System.Collections.Hashtable]$errorParams = @{
						Exception    = [System.Management.Automation.ItemNotFoundException]::new("Application criteria was provided but [$($applications.Length)] applications were found within [$($ValidationTimeout.TotalSeconds)s] after installation. Must be exactly [1].")
						Category     = [System.Management.Automation.ErrorCategory]::InvalidResult
						ErrorId      = if ($applications.Length -gt 1) { 'MultipleApplicationsFound' } else { 'NoApplicationFound' }
						TargetObject = $Criteria
					}
					throw (New-ADTErrorRecord @errorParams)
				}

				if (-not $NoCache -and
					$CacheDirectory -and
					-not [System.String]::IsNullOrWhiteSpace($applications[0].UninstallStringFilePath)
				) {
					$uninstallFiles.Add([PSADTNXT.Shell.NxtCommandLine]::SearchPath($applications[0].UninstallStringFilePath, [System.EnvironmentVariableTarget]::Machine))
					$uninstallFileBackupDirectory = [System.IO.Path]::Combine($CacheDirectory, 'neo42-Source', $applications[0].PSChildName)

					switch ($Method) {
						([PSADTNXT.Deployment.DeploymentMethod]::InnoSetup) {
							if ($uninstallFiles) {
								$uninstallFiles.AddRange([System.IO.FileInfo[]]@(Get-Item -Path "$($uninstallFiles[0].Directory.FullName)\unins[0-9][0-9][0-9].*" -ErrorAction SilentlyContinue))
							}
						}
					}
				}
			}

			if (-not $NoCache -and $uninstallFiles.Count -gt 0 -and $uninstallFileBackupDirectory) {
				try {
					if (-not $uninstallFileBackupDirectory.Exists) { $uninstallFileBackupDirectory.Create() }
					Copy-Item -Path @($uninstallFiles.FullName | Select-Object -Unique) -Destination $uninstallFileBackupDirectory.FullName -Force
					Write-ADTLogEntry -Message 'Successfully copied the uninstaller files to the source directory.' -DebugMessage
				}
				catch {
					Write-ADTLogEntry -Severity Error -Message 'Could not copy the uninstaller files to the source directory.'
					Write-ADTLogEntry -Severity Error -Message (Resolve-ADTErrorRecord -ErrorRecord $_)
				}
			}

			return $result
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
