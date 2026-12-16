BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'Open-NXTWinGetSession' {
	BeforeAll {
		[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
		[System.String]$rootPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [System.IO.Path]::GetRandomFileName())
		$null = [System.IO.Directory]::CreateDirectory($rootPath)
		[System.IO.File]::WriteAllText("$rootPath\neo42WingetConfig.json", '{ "PackageName": "lessmsi", "Publisher": "Scott Willeke", "AppsAndFeaturesEntries": [] }')

		# The manifest is read from the directory of the deployment script. The property is read-only, so its backing field is redirected for this test.
		[System.Reflection.FieldInfo]$scriptField = $adtSession.NXT.GetType().GetField('<DeployAppScript>k__BackingField', [System.Reflection.BindingFlags]'Instance, NonPublic')
		[System.IO.FileInfo]$originalScript = $adtSession.NXT.DeployAppScript
		$scriptField.SetValue($adtSession.NXT, [System.IO.FileInfo]"$rootPath\Deploy-Application.ps1")

		$original = @{
			InstallLocation  = $adtSession.NXT.InstallLocation
			InstallMethod    = $adtSession.NXT.Install.Method
			InstallTarget    = $adtSession.NXT.Install.Target
			UninstallMethod  = $adtSession.NXT.Uninstall.Method
			UninstallTarget  = $adtSession.NXT.Uninstall.Target
			UninstallArgs    = $adtSession.NXT.Uninstall.Arguments
			UninstallDefault = $adtSession.NXT.Uninstall.Defaults
			DetectionEnabled = $adtSession.NXT.Detection.Enabled
			Criteria         = $adtSession.NXT.Detection.Criteria
			VersionMatchMode = $adtSession.NXT.Detection.VersionMatchMode
			SoftMigration    = $adtSession.NXT.SoftMigration.Enabled
		}
	}

	BeforeEach {
		# State of a generated package: the target is the executable and the criteria refer to the package GUID
		$adtSession.NXT.Install.Method = [PSADTNXT.Deployment.DeploymentMethod]::Copy
		$adtSession.NXT.Install.Target = 'lessmsi-gui.exe'
		$adtSession.NXT.Uninstall.Method = [PSADTNXT.Deployment.DeploymentMethod]::Copy
		$adtSession.NXT.Uninstall.Target = [System.String]::Empty
		$adtSession.NXT.Detection.Enabled = $true
		$adtSession.NXT.Detection.Criteria = $original.Criteria
		$adtSession.NXT.SoftMigration.Enabled = $true
	}

	AfterAll {
		$adtSession.NXT.InstallLocation = $original.InstallLocation
		$adtSession.NXT.Install.Method = $original.InstallMethod
		$adtSession.NXT.Install.Target = $original.InstallTarget
		$adtSession.NXT.Uninstall.Method = $original.UninstallMethod
		$adtSession.NXT.Uninstall.Target = $original.UninstallTarget
		$adtSession.NXT.Uninstall.Arguments = $original.UninstallArgs
		$adtSession.NXT.Uninstall.Defaults = $original.UninstallDefault
		$adtSession.NXT.Detection.Enabled = $original.DetectionEnabled
		$adtSession.NXT.Detection.Criteria = $original.Criteria
		$adtSession.NXT.Detection.VersionMatchMode = $original.VersionMatchMode
		$adtSession.NXT.SoftMigration.Enabled = $original.SoftMigration
		$null = $adtSession.NXT.Variables.Remove('PSAppDeployToolkit.Neo42.Extensions.WinGet.Detection')
		$scriptField.SetValue($adtSession.NXT, $originalScript)
		Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
	}

	Context 'When opening a session for a portable application' {
		BeforeEach {
			$adtSession.NXT.InstallLocation = "$rootPath\Scott Willeke\lessmsi"
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Open-NXTWinGetSession }
		}

		It 'Should use the install location as target' {
			$adtSession.NXT.Install.Target | Should -Be "$rootPath\Scott Willeke\lessmsi"
			$adtSession.NXT.Uninstall.Method | Should -Be ([PSADTNXT.Deployment.DeploymentMethod]::Copy)
			$adtSession.NXT.Uninstall.Target | Should -Be "$rootPath\Scott Willeke\lessmsi"
		}

		It 'Should disable everything that depends on an application store' {
			$adtSession.NXT.Detection.Enabled | Should -BeFalse
			$adtSession.NXT.Detection.Criteria | Should -BeNullOrEmpty
			$adtSession.NXT.SoftMigration.Enabled | Should -BeFalse
		}
	}

	Context 'When opening a session for any other deployment method' {
		# Uses all methods of the enum, so a new method has to keep its installer as well
		It 'Should keep the configured installer for the method [<_>]' -ForEach @([System.Enum]::GetNames([PSADTNXT.Deployment.DeploymentMethod]) | Where-Object { $_ -ne 'Copy' }) {
			if ($_ -eq 'AppX' -and $PSVersionTable.PSEdition -eq 'Core') {
				Set-ItResult -Skipped -Because 'Get-AppxProvisionedPackage fails in PowerShell 7 (class not registered)'
			}
			$adtSession.NXT.InstallLocation = "$rootPath\Scott Willeke\lessmsi"
			$adtSession.NXT.Install.Method = $_
			$adtSession.NXT.Install.Target = 'setup.exe'
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Open-NXTWinGetSession }
			$adtSession.NXT.Install.Target | Should -Be 'setup.exe'
			$adtSession.NXT.Uninstall.Target | Should -BeNullOrEmpty
			$adtSession.NXT.Detection.VersionMatchMode | Should -Be ([PSADTNXT.Application.VersionMatchMode]::TargetPrecision)
			# Without criteria, the toolkit relies on the detection status set by the hooks of the module
			$adtSession.NXT.Detection.Enabled | Should -BeTrue
			($null -eq $adtSession.NXT.Detection.Criteria) | Should -Be ($_ -ne 'AppX')
		}
	}

	Context 'When the manifest defines installer switches' {
		BeforeAll {
			[System.String]$configPath = "$rootPath\neo42WingetConfig.json"
			[System.String]$originalConfig = [System.IO.File]::ReadAllText($configPath)
			[System.String]$argumentsVariable = 'PSAppDeployToolkit.Neo42.Extensions.WinGet.InstallArguments'
			[System.String]$logPath = [System.IO.Path]::Combine($adtSession.LogPath, 'Install.log')
			[System.Collections.Hashtable]$originalInstall = @{
				Arguments     = $adtSession.NXT.Install.Arguments
				Defaults      = $adtSession.NXT.Install.Defaults
				LogName       = $adtSession.NXT.Install.LogName
				NoLog         = $adtSession.NXT.Install.NoLog
				IsInstalled   = $adtSession.NXT.Detection.IsInstalled
				Application   = $adtSession.NXT.Detection.Application
				VersionStatus = $adtSession.NXT.Detection.VersionStatus
			}

			function Open-TestSession {
				param ([System.String]$Switches, [System.String]$Method = 'Setup', [System.String]$Arguments, [System.Boolean]$Defaults = $true, [System.String]$Location, [System.String]$Required = 'false')
				[System.IO.File]::WriteAllText($configPath, "{ `"PackageName`": `"lessmsi`", `"Publisher`": `"Scott Willeke`", `"InstallLocationRequired`": $Required, `"InstallerSwitches`": $Switches }")
				$adtSession.NXT.InstallLocation = if ($Location) { $Location } else { $null }
				$adtSession.NXT.Install.Method = $Method
				$adtSession.NXT.Install.Arguments = $Arguments
				$adtSession.NXT.Install.Defaults = $Defaults
				$adtSession.NXT.Install.LogName = 'Install.log'
				$adtSession.NXT.Install.NoLog = $false
				InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Open-NXTWinGetSession }
			}
		}
		AfterAll {
			[System.IO.File]::WriteAllText($configPath, $originalConfig)
			$null = $adtSession.NXT.Variables.Remove($argumentsVariable)
			$adtSession.NXT.Install.Arguments = $originalInstall.Arguments
			$adtSession.NXT.Install.Defaults = $originalInstall.Defaults
			$adtSession.NXT.Install.LogName = $originalInstall.LogName
			$adtSession.NXT.Install.NoLog = $originalInstall.NoLog
			$adtSession.NXT.Detection.IsInstalled = $originalInstall.IsInstalled
			$adtSession.NXT.Detection.Application = $originalInstall.Application
			$adtSession.NXT.Detection.VersionStatus = $originalInstall.VersionStatus
		}

		It 'Should use the arguments [<Expected>] for <Method> with <Switches>' -ForEach @(
			@{ Method = 'Setup'; Switches = '{ "Silent": "--quiet", "SilentWithProgress": "--passive", "Custom": "--wait --campaign \"winget\"" }'; Expected = '--quiet --wait --campaign "winget"' }
			# The WinGet defaults are used without any switch in the manifest
			@{ Method = 'MSI'; Switches = 'null'; Expected = '/quiet /norestart' }
			@{ Method = 'Burn'; Switches = 'null'; Expected = '/quiet /norestart /log "<LOG>"' }
			@{ Method = 'Nullsoft'; Switches = '{ "Silent": "", "Custom": null }'; Expected = '/S' }
			@{ Method = 'InnoSetup'; Switches = '{ "Custom": "/ALLUSERS" }'; Expected = '/SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG="<LOG>" /ALLUSERS' }
			@{ Method = 'Setup'; Switches = 'null'; Expected = '' }
			# The manifest replaces the defaults, even with a blank value
			@{ Method = 'InnoSetup'; Switches = '{ "Silent": "/VERYSILENT", "SilentWithProgress": "/SILENT" }'; Expected = '/VERYSILENT /LOG="<LOG>"' }
			@{ Method = 'Nullsoft'; Switches = '{ "Silent": " " }'; Expected = '' }
			# Every missing switch is replaced by its own default, so another switch of the manifest is only used if there is no default
			@{ Method = 'InnoSetup'; Switches = '{ "SilentWithProgress": "/SILENT" }'; Expected = '/SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG="<LOG>"' }
			@{ Method = 'Setup'; Switches = '{ "SilentWithProgress": "--passive" }'; Expected = '--passive' }
			# Values are not expanded by PowerShell
			@{ Method = 'MSI'; Switches = '{ "Custom": "NAME=$HOME" }'; Expected = '/quiet /norestart NAME=$HOME' }
			# Other switches of the manifest are ignored and the upgrade switch does not apply to an installation
			@{ Method = 'Setup'; Switches = '{ "Interactive": "/i", "InstallLocation": "/D=<INSTALLPATH>", "Upgrade": "update", "Repair": "/r", "Custom": "/x" }'; Expected = '/x' }
		) {
			Open-TestSession -Switches $Switches -Method $Method -Location "$rootPath\App"
			$adtSession.NXT.Install.Arguments | Should -BeExactly $Expected.Replace('<LOG>', $logPath)
			# The default and log arguments of the toolkit configuration must not be added
			$adtSession.NXT.Install.Defaults | Should -BeFalse
			# The log of MSI cannot be disabled
			$adtSession.NXT.Install.NoLog | Should -Be ($Method -ne 'MSI')
		}

		It 'Should not change the arguments of a portable application' {
			Open-TestSession -Switches '{ "Custom": "/ALLUSERS" }' -Method 'Copy' -Location "$rootPath\App"
			$adtSession.NXT.Install.Arguments | Should -BeNullOrEmpty
		}

		It 'Should ignore the arguments of the package configuration (defaults: <_>)' -ForEach @($true, $false) {
			Open-TestSession -Switches '{ "Silent": "--quiet", "Custom": "--wait" }' -Arguments '--custom' -Defaults $_
			$adtSession.NXT.Install.Arguments | Should -BeExactly '--quiet --wait'
			$adtSession.NXT.Install.Defaults | Should -BeFalse
			$adtSession.NXT.Install.NoLog | Should -BeTrue
		}

		It 'Should use the arguments [<Expected>] for <Method> if the install location is required: <Required>' -ForEach @(
			@{ Method = 'Setup'; Required = 'true'; Switches = '{ "Silent": "/S", "InstallLocation": "/path \"<INSTALLPATH>\"", "Custom": "/x" }'; Expected = '/S /x /path "C:\My App"' }
			@{ Method = 'Setup'; Required = 'false'; Switches = '{ "Silent": "/S", "InstallLocation": "/path \"<INSTALLPATH>\"" }'; Expected = '/S' }
			@{ Method = 'Setup'; Required = 'null'; Switches = '{ "Silent": "/S", "InstallLocation": "/path \"<INSTALLPATH>\"" }'; Expected = '/S' }
			@{ Method = 'MSI'; Required = 'true'; Switches = '{ "InstallLocation": "INSTALLDIR=\"<INSTALLPATH>\"" }'; Expected = '/quiet /norestart INSTALLDIR="C:\My App"' }
			# The common switch of the installer type is used if the manifest does not define one
			@{ Method = 'MSI'; Required = 'true'; Switches = 'null'; Expected = '/quiet /norestart TARGETDIR="C:\My App"' }
			@{ Method = 'Burn'; Required = 'true'; Switches = 'null'; Expected = '/quiet /norestart /log "<LOG>" TARGETDIR="C:\My App"' }
			@{ Method = 'InnoSetup'; Required = 'true'; Switches = 'null'; Expected = '/SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG="<LOG>" /DIR="C:\My App"' }
			@{ Method = 'Nullsoft'; Required = 'true'; Switches = '{ "Custom": "/x" }'; Expected = '/S /x /D=C:\My App' }
			@{ Method = 'Setup'; Required = 'true'; Switches = '{ "Silent": "/S" }'; Expected = '/S' }
		) {
			Open-TestSession -Method $Method -Switches $Switches -Required $Required -Location 'C:\My App\'
			$adtSession.NXT.Install.Arguments | Should -BeExactly $Expected.Replace('<LOG>', $logPath)
		}

		It 'Should use the switches [<Expected>] if the progress may be shown and the defaults are [<Default>]' -ForEach @(
			@{ Default = $null; Progress = '/p'; Silent = '/s'; Expected = '/p' }
			@{ Default = $null; Progress = $null; Silent = '/s'; Expected = '/s' }
			@{ Default = '/default'; Progress = $null; Silent = '/s'; Expected = '/default' }
		) {
			[PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]$switches = [PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]::new()
			if ($Progress) { $switches.SilentWithProgress = $Progress }
			if ($Silent) { $switches.Silent = $Silent }
			[PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]$defaults = [PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]::new()
			if ($Default) { $defaults.SilentWithProgress = $Default }
			[PSADTNXT.WinGet.Configuration.NxtInstallArguments]::new($switches, $defaults, $false).GetArguments($false) | Should -BeExactly $Expected
		}

		It 'Should fail if a required install location is missing in the package configuration' {
			{ Open-TestSession -Switches '{ "Silent": "/S" }' -Required 'true' } | Should -Throw -ErrorId 'InstallLocationNotSpecified*'
		}

		It 'Should use the log switch [<Expected>] for [<Method>] with <Switches>' -ForEach @(
			@{ Method = 'Setup'; Switches = '{ "Silent": "/q", "Log": "/l=<LOGPATH>" }'; Expected = ' /l=<LOG>' }
			@{ Method = 'Setup'; Switches = '{ "Silent": "/q" }'; Expected = '' }
			@{ Method = 'Nullsoft'; Switches = '{ "Silent": "/q" }'; Expected = '' }
			@{ Method = 'MSI'; Switches = '{ "Silent": "/q" }'; Expected = '' }
			@{ Method = 'Burn'; Switches = '{ "Silent": "/q" }'; Expected = ' /log "<LOG>"' }
			@{ Method = 'MSI'; Switches = '{ "Silent": "/q", "Log": "/l*v \"<LOGPATH>\"" }'; Expected = ' /l*v "<LOG>"' }
			@{ Method = 'InnoSetup'; Switches = '{ "Silent": "/q" }'; Expected = ' /LOG="<LOG>"' }
			# A blank value disables the log
			@{ Method = 'Burn'; Switches = '{ "Silent": "/q", "Log": " " }'; Expected = '' }
		) {
			Open-TestSession -Method $Method -Switches $Switches
			$adtSession.NXT.Install.Arguments | Should -BeExactly "/q$Expected".Replace('<LOG>', $logPath)
		}

		It 'Should use the arguments [<Expected>] if <Description>' -ForEach @(
			@{ Description = 'an older version is installed'; IsInstalled = $true; Status = 'Update'; Changed = $null; Expected = '/S --remove-first' }
			@{ Description = 'the older version was uninstalled'; IsInstalled = $false; Status = 'Equal'; Changed = $null; Expected = '/S' }
			@{ Description = 'the same version is installed'; IsInstalled = $true; Status = 'Equal'; Changed = $null; Expected = '/S' }
			@{ Description = 'the package script changed the arguments'; IsInstalled = $true; Status = 'Update'; Changed = '/custom'; Expected = '/custom' }
		) {
			Open-TestSession -Switches '{ "Silent": "/S", "Upgrade": "--remove-first" }'
			$adtSession.NXT.Detection.IsInstalled = $IsInstalled
			$adtSession.NXT.Detection.VersionStatus = $Status
			if ($Changed) { $adtSession.NXT.Install.Arguments = $Changed }
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Add-NXTWinGetUpgradeArgument }
			$adtSession.NXT.Install.Arguments | Should -BeExactly $Expected
		}
	}

	Context 'When no install location is configured' {
		It 'Should throw for a portable application' {
			$adtSession.NXT.InstallLocation = $null
			{ InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Open-NXTWinGetSession } } | Should -Throw -ErrorId 'InstallLocationNotSpecified*'
		}
	}
}
