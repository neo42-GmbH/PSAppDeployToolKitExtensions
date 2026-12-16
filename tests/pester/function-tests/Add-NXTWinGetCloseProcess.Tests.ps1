BeforeDiscovery {
	. "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1"
	# Processes started in session 0 are ignored by the function
	[System.Boolean]$isSessionZero = [System.Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0
}

Describe 'Add-NXTWinGetCloseProcess' {
	BeforeAll {
		[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
		[System.Collections.Hashtable]$original = @{
			InstallLocation = $adtSession.NXT.InstallLocation
			Enabled         = $adtSession.NXT.Detection.Enabled
			Application     = $adtSession.NXT.Detection.Application
			CloseProcesses  = $adtSession.NXT.CloseProcesses.ToArray()
		}

		# Copies of a harmless executable that waits for a minute
		# The temporary directory may be located in the Windows directory, which is ignored
		[System.String]$rootPath = [System.IO.Path]::Combine([System.Environment]::GetFolderPath('CommonApplicationData'), [System.IO.Path]::GetRandomFileName())
		[System.Collections.Hashtable]$executables = @{
			App         = "$rootPath\NxtTestApp\NxtTestApp.exe"
			Sub         = "$rootPath\NxtTestApp\bin\NxtTestSub.exe"
			Neighbour   = "$rootPath\NxtTestApp2\NxtTestNeighbour.exe"
			Uninstaller = "$rootPath\NxtTestApp\uninstall.exe"
		}
		[System.Collections.Generic.List[System.Diagnostics.Process]]$processes = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
		foreach ($name in 'App', 'Sub', 'Neighbour') {
			$null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($executables[$name]))
			[System.IO.File]::Copy([System.IO.Path]::Combine([System.Environment]::GetFolderPath('System'), 'PING.EXE'), $executables[$name])
			$processes.Add((Start-Process -FilePath $executables[$name] -ArgumentList '-n 120 127.0.0.1' -WindowStyle Hidden -PassThru))
		}

		function Invoke-TestFunction {
			param ([System.String]$InstallLocation, [System.String]$Uninstaller, [System.String]$PackageLocation)
			$adtSession.NXT.Detection.Enabled = $true
			$adtSession.NXT.InstallLocation = if ($PackageLocation) { $PackageLocation } else { $null }
			$adtSession.NXT.Detection.Application = [PSADT.Types.InstalledApplication]::new(
				'Test\NxtTestApp', 'Test', 'NxtTestApp', $null, 'NxtTestApp', '1.0', $(if ($Uninstaller) { "`"$Uninstaller`" /S" }), $null, $null,
				$(if ($InstallLocation) { [System.IO.DirectoryInfo]$InstallLocation }), $null, 'Test', $null, $null, $false, $false, $true
			)
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Add-NXTWinGetCloseProcess }
			@($adtSession.NXT.CloseProcesses | ForEach-Object { $_.ProcessDefinition.Name } | Sort-Object)
		}
	}

	BeforeEach { $adtSession.NXT.CloseProcesses.Clear() }

	AfterAll {
		foreach ($process in $processes) { if (-not $process.HasExited) { $process.Kill(); $process.WaitForExit() } }
		$adtSession.NXT.InstallLocation = $original.InstallLocation
		$adtSession.NXT.Detection.Enabled = $original.Enabled
		$adtSession.NXT.Detection.Application = $original.Application
		$adtSession.NXT.CloseProcesses.Clear()
		foreach ($closeProcess in $original.CloseProcesses) { $adtSession.NXT.CloseProcesses.Add($closeProcess) }
		Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
	}

	It 'Should add the processes within the install location of the application' -Skip:$isSessionZero {
		Invoke-TestFunction -InstallLocation "$rootPath\NxtTestApp" | Should -Be @($executables.Sub, $executables.App)
	}

	It 'Should add the processes within the install location of the package' -Skip:$isSessionZero {
		Invoke-TestFunction -PackageLocation "$rootPath\NxtTestApp\" | Should -Be @($executables.Sub, $executables.App)
	}

	It 'Should only add the processes next to the uninstaller' -Skip:$isSessionZero {
		Invoke-TestFunction -Uninstaller $executables.Uninstaller | Should -Be @($executables.App)
	}

	It 'Should not block the added processes' {
		$null = Invoke-TestFunction -InstallLocation "$rootPath\NxtTestApp"
		$adtSession.NXT.CloseProcesses | ForEach-Object { $_.AllowBlocking | Should -BeFalse }
	}

	It 'Should keep the process defined by the package as <Name>' -ForEach @(
		@{ Name = 'name' }
		@{ Name = 'path' }
	) {
		[System.String]$definition = if ($Name -eq 'name') { 'NxtTestApp' } else { $executables.App }
		$adtSession.NXT.CloseProcesses.Add([PSADTNXT.ProcessManagement.NxtCloseProcess]::new($definition, 'Custom'))
		Invoke-TestFunction -Uninstaller $executables.Uninstaller | Should -Be @($definition)
		$adtSession.NXT.CloseProcesses[0].ProcessDefinition.Description | Should -Be 'Custom'
	}

	It 'Should ignore the shared directory [<_>]' -ForEach @(
		"$env:SystemDrive\"
		$env:windir
		"$env:windir\System32"
		$env:ProgramFiles
		${env:ProgramFiles(x86)}
		$env:ProgramData
		"$env:SystemDrive\Users"
	) {
		Invoke-TestFunction -InstallLocation $_ -Uninstaller "$_\uninstall.exe" | Should -BeNullOrEmpty
	}

	It 'Should never add the deployment itself' {
		[System.String]$hostPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
		Invoke-TestFunction -InstallLocation ([System.IO.Path]::GetDirectoryName($hostPath)) | Should -Not -Contain $hostPath
	}

	It 'Should not add anything without a known directory' {
		Invoke-TestFunction -Uninstaller 'MsiExec.exe' | Should -BeNullOrEmpty
	}
}
