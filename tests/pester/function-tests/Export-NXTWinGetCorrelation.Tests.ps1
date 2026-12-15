BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'WinGet correlation' {
	BeforeAll {
		[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
		[System.String]$variableName = 'PSAppDeployToolkit.Neo42.Extensions.WinGet.Detection'
		[System.String]$uninstallPath = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
		[System.String]$keyPrefix = "NxtCorrelationTest_$([System.Guid]::NewGuid().ToString('N'))"

		function New-TestApplication {
			param ([System.String]$Name, [System.String]$Publisher, [System.String]$Version = '1.0', [System.String]$Key = $Name, [System.Boolean]$Hidden)
			[PSADT.Types.InstalledApplication]::new(
				"TestRegistry\Uninstall\$Key", 'TestRegistry\Uninstall', $Key, $null, $Name, $Version,
				$null, $null, $null, $null, $null, $Publisher, $null, $null, $Hidden, $false, $true
			)
		}

		function New-TestCorrelator {
			param ([System.String]$Name, [System.String]$Publisher, [PSADT.Types.InstalledApplication]$Known, [System.TimeSpan]$SettleTime = [System.TimeSpan]::Zero)
			[PSADTNXT.WinGet.Configuration.WinGetConfigModel]$model = [PSADTNXT.WinGet.Configuration.WinGetConfigModel]@{ PackageName = $Name; Publisher = $Publisher }
			# Never matches, as the manifest does not describe the application correctly
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]::new($model, { $_.PSChildName -like 'NxtCorrelationTest_*_Manifest' }, $Known, $SettleTime)
		}

		function Add-TestKey {
			param ([System.String]$Key, [System.String]$Name, [System.String]$Publisher, [System.String]$Version = '1.0')
			[Microsoft.Win32.RegistryKey]$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
			[Microsoft.Win32.RegistryKey]$applicationKey = $baseKey.CreateSubKey("$uninstallPath\$($keyPrefix)_$Key", $true)
			$applicationKey.SetValue('DisplayName', $Name)
			$applicationKey.SetValue('Publisher', $Publisher)
			$applicationKey.SetValue('DisplayVersion', $Version)
			$applicationKey.Dispose()
			$baseKey.Dispose()
		}

		function Remove-TestKey {
			[Microsoft.Win32.RegistryKey]$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
			[Microsoft.Win32.RegistryKey]$uninstallKey = $baseKey.OpenSubKey($uninstallPath, $true)
			foreach ($name in $uninstallKey.GetSubKeyNames()) { if ($name.StartsWith($keyPrefix)) { $uninstallKey.DeleteSubKeyTree($name) } }
			$uninstallKey.Dispose()
			$baseKey.Dispose()
		}
	}

	Context 'When scoring an application' {
		It 'Should score [<DisplayName>] of [<Publisher>] with [<Expected>] for the package [<PackageName>]' -ForEach @(
			@{ PackageName = 'REAPER'; PackagePublisher = 'Cockos Incorporated'; DisplayName = 'REAPER (x64)'; Publisher = 'Cockos'; Expected = 1 }
			# The publisher is part of the name on one side only
			@{ PackageName = 'Microsoft SQL Server Management Studio 22'; PackagePublisher = 'Microsoft Corporation'; DisplayName = 'SQL Server Management Studio 22'; Publisher = 'Microsoft Corporation'; Expected = 1 }
			# Different publisher: 0.8 * 2/3 + 0.2
			@{ PackageName = 'Podman Desktop'; PackagePublisher = 'Red Hat, Inc.'; DisplayName = 'Podman Desktop 1.31.0'; Publisher = 'Podman Desktop'; Expected = 0.733 }
			# 1 of 5 words differs: 0.8 * (2/3 * 4/5 + 1/3) + 0.2
			@{ PackageName = 'Citrix Workspace'; PackagePublisher = 'Citrix Systems, Inc.'; DisplayName = 'Citrix Workspace 2607'; Publisher = 'Citrix Systems, Inc.'; Expected = 0.893 }
			# The publisher alone is no match
			@{ PackageName = 'PowerToys'; PackagePublisher = 'Microsoft Corporation'; DisplayName = 'Teams'; Publisher = 'Microsoft Corporation'; Expected = 0.2 }
			# Only the name is needed if it is equal without the publisher
			@{ PackageName = 'PowerToys'; PackagePublisher = 'Microsoft Corporation'; DisplayName = 'PowerToys'; Publisher = $null; Expected = 1 }
		) {
			[System.Math]::Round([PSADTNXT.WinGet.Correlation.NxtCorrelationScore]::Calculate($PackageName, $PackagePublisher, $DisplayName, $Publisher, $true), 3) | Should -Be $Expected
		}
	}

	Context 'When correlating the registered applications' {
		BeforeAll {
			[PSADT.Types.InstalledApplication]$ssms21 = New-TestApplication 'SQL Server Management Studio 21' 'Microsoft Corporation' '21.6.17'
			[PSADT.Types.InstalledApplication]$ssms22 = New-TestApplication 'SQL Server Management Studio 22' 'Microsoft Corporation' '22.12.1'
			[PSADT.Types.InstalledApplication]$installer = New-TestApplication 'Microsoft Visual Studio Installer' 'Microsoft Corporation' '4.1'
			[PSADT.Types.InstalledApplication[]]$none = @()
			[System.Collections.Hashtable]$ssmsPackage = @{ Name = 'Microsoft SQL Server Management Studio 22'; Publisher = 'Microsoft Corporation' }
		}

		It 'Should find the new application with the best score' {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator @ssmsPackage
			$correlator.CaptureSnapshot([PSADT.Types.InstalledApplication[]]@($ssms21))
			$correlator.Correlate([PSADT.Types.InstalledApplication[]]@($ssms21, $installer, $ssms22), $none).PSChildName | Should -Be $ssms22.PSChildName
			$correlator.Application.PSChildName | Should -Be $ssms22.PSChildName
		}

		It 'Should never use a similar application that existed before' {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator @ssmsPackage
			$correlator.CaptureSnapshot([PSADT.Types.InstalledApplication[]]@($ssms21))
			$correlator.Correlate([PSADT.Types.InstalledApplication[]]@($ssms21), $none) | Should -BeNullOrEmpty
			$correlator.Reason | Should -Be 'no new or updated application'
		}

		It 'Should find an application that was updated in place' {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator 'Podman Desktop' 'Red Hat'
			$correlator.CaptureSnapshot([PSADT.Types.InstalledApplication[]]@(New-TestApplication 'Podman Desktop' 'Podman Desktop' '1.30' 'podman'))
			$correlator.Correlate([PSADT.Types.InstalledApplication[]]@(New-TestApplication 'Podman Desktop' 'Podman Desktop' '1.31' 'podman'), $none).DisplayVersion | Should -Be '1.31'
		}

		It 'Should not use an application if <Description>' -ForEach @(
			@{ Description = 'the score is too low'; Applications = @(@{ Name = 'Teams'; Publisher = 'Microsoft Corporation' }); Reason = 'the best score is below the threshold*' }
			@{ Description = 'two scores are too close'; Applications = @(@{ Name = 'Podman Desktop'; Publisher = 'A' }, @{ Name = 'Podman Desktop (x64)'; Publisher = 'B' }); Reason = 'the best scores are not significantly different*' }
			@{ Description = 'it is a system component'; Applications = @(@{ Name = 'Podman Desktop'; Publisher = 'Red Hat'; Hidden = $true }); Reason = 'no new or updated application' }
		) {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator 'Podman Desktop' 'Red Hat'
			$correlator.CaptureSnapshot($none)
			[PSADT.Types.InstalledApplication[]]$registered = @(foreach ($arguments in $Applications) { New-TestApplication @arguments })
			$correlator.Correlate($registered, $none) | Should -BeNullOrEmpty
			$correlator.Reason | Should -BeLike $Reason
		}

		It 'Should prefer the manifest match over the score' {
			[PSADT.Types.InstalledApplication]$match = New-TestApplication 'Something else' 'Somebody'
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator @ssmsPackage
			$correlator.CaptureSnapshot($none)
			$correlator.Correlate([PSADT.Types.InstalledApplication[]]@($ssms22, $match), [PSADT.Types.InstalledApplication[]]@($match)).PSChildName | Should -Be $match.PSChildName
		}

		It 'Should use the new one of multiple manifest matches' {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator @ssmsPackage
			$correlator.CaptureSnapshot([PSADT.Types.InstalledApplication[]]@($ssms21))
			[PSADT.Types.InstalledApplication[]]$both = @($ssms21, $ssms22)
			$correlator.Correlate($both, $both).PSChildName | Should -Be $ssms22.PSChildName
		}

		It 'Should use the known application if the installer does not change anything' {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator @ssmsPackage -Known $ssms22
			[PSADT.Types.InstalledApplication[]]$registered = @($ssms21, $ssms22)
			$correlator.CaptureSnapshot($registered)
			$correlator.Correlate($registered, $none).PSChildName | Should -Be $ssms22.PSChildName
		}

		It 'Should wait until the best application does not change anymore' {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator 'Podman Desktop' 'Red Hat' -SettleTime ([System.TimeSpan]::FromSeconds(1))
			[PSADT.Types.InstalledApplication]$component = New-TestApplication 'Podman Desktop Helper' 'Red Hat'
			[PSADT.Types.InstalledApplication]$application = New-TestApplication 'Podman Desktop' 'Red Hat'
			$correlator.CaptureSnapshot($none)
			$correlator.Correlate([PSADT.Types.InstalledApplication[]]@($component), $none) | Should -BeNullOrEmpty
			Start-Sleep -Milliseconds 1100
			$correlator.Correlate([PSADT.Types.InstalledApplication[]]@($component, $application), $none) | Should -BeNullOrEmpty
			Start-Sleep -Milliseconds 1100
			$correlator.Correlate([PSADT.Types.InstalledApplication[]]@($component, $application), $none).PSChildName | Should -Be 'Podman Desktop'
		}

		It 'Should use an application that existed before as last resort if <Description>' -ForEach @(
			@{ Description = 'it has the expected version'; Target = '22.12.1'; Expected = 'SQL Server Management Studio 22' }
			@{ Description = 'it matches the precision of the expected version'; Target = '22.12'; Expected = 'SQL Server Management Studio 22' }
		) {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator @ssmsPackage
			[PSADT.Types.InstalledApplication[]]$registered = @($ssms21, $ssms22, $installer)
			$correlator.CaptureSnapshot($registered)
			$correlator.CorrelateByVersion($registered, $Target, 'TargetPrecision').PSChildName | Should -Be $Expected
		}

		It 'Should not use an application that existed before if <Description>' -ForEach @(
			@{ Description = 'only a similar one with another version is installed'; Target = '22.12.1'; Applications = @(@{ Name = 'SQL Server Management Studio 21'; Publisher = 'Microsoft Corporation'; Version = '21.6.17' }) }
			@{ Description = 'only an unrelated one has the expected version'; Target = '22.12.1'; Applications = @(@{ Name = 'Teams'; Publisher = 'Microsoft Corporation'; Version = '22.12.1' }) }
			@{ Description = 'two are equally similar'; Target = '22.12.1'; Applications = @(@{ Name = 'SQL Server Management Studio 22'; Publisher = 'A'; Version = '22.12.1' }, @{ Name = 'SQL Server Management Studio 22 (x64)'; Publisher = 'A'; Version = '22.12.1' }) }
			@{ Description = 'its version is unknown'; Target = '22.12.1'; Applications = @(@{ Name = 'SQL Server Management Studio 22'; Publisher = 'Microsoft Corporation'; Version = '' }) }
			@{ Description = 'no version is expected'; Target = $null; Applications = @(@{ Name = 'SQL Server Management Studio 22'; Publisher = 'Microsoft Corporation'; Version = '22.12.1' }) }
		) {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator @ssmsPackage
			[PSADT.Types.InstalledApplication[]]$registered = @(foreach ($arguments in $Applications) { New-TestApplication @arguments })
			$correlator.CaptureSnapshot($registered)
			$correlator.CorrelateByVersion($registered, $Target, 'TargetPrecision') | Should -BeNullOrEmpty
		}

		It 'Should throw without a snapshot' {
			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = New-TestCorrelator @ssmsPackage
			{ $correlator.Correlate($none, $none) } | Should -Throw
		}
	}

	Context 'When identifying the application after the installation' {
		BeforeAll {
			[System.Collections.Hashtable]$original = @{
				Enabled    = $adtSession.NXT.Detection.Enabled
				Criteria   = $adtSession.NXT.Detection.Criteria
				Target     = $adtSession.NXT.Detection.TargetVersion
				Hide       = $adtSession.NXT.Detection.Hide
				HookPoint  = $adtSession.NXT.LastRunHookPoint
			}

			function Set-TestDetection {
				param ([PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$Correlator)
				$adtSession.NXT.Variables[$variableName] = [PSADTNXT.WinGet.Correlation.NxtDetectionState]::new($Correlator)
				InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Save-NXTWinGetSnapshot }
			}

			function Resolve-TestInstallation {
				InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Resolve-NXTWinGetInstallation -Timeout 1 }
			}
		}
		BeforeEach {
			$adtSession.NXT.Detection.Enabled = $true
			$adtSession.NXT.Detection.Criteria = $null
			$adtSession.NXT.Detection.TargetVersion = '1.0'
			$adtSession.NXT.Detection.Hide = $true
		}
		AfterEach {
			$null = $adtSession.NXT.ManagedApplications.RemoveAll([System.Predicate[PSADTNXT.Application.NxtApplicationCriteria]] { param ($item) "$($item.Identifier)".StartsWith($keyPrefix) })
			Remove-TestKey
		}
		AfterAll {
			$null = $adtSession.NXT.Variables.Remove($variableName)
			$adtSession.NXT.Detection.Enabled = $original.Enabled
			$adtSession.NXT.Detection.Criteria = $original.Criteria
			$adtSession.NXT.Detection.TargetVersion = $original.Target
			$adtSession.NXT.Detection.Hide = $original.Hide
			$adtSession.NXT.Detection.IsInstalled = $false
			$adtSession.NXT.Detection.Application = $null
			$adtSession.NXT.LastRunHookPoint = $original.HookPoint
		}

		It 'Should set the detection status although the manifest does not match' {
			Set-TestDetection (New-TestCorrelator 'Podman Desktop' 'Red Hat')
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop'
			Resolve-TestInstallation
			$adtSession.NXT.Detection.IsInstalled | Should -BeTrue
			$adtSession.NXT.Detection.Application.PSChildName | Should -Be "$($keyPrefix)_podman"
			$adtSession.NXT.Detection.VersionStatus | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Equal)
			$adtSession.NXT.Detection.Criteria | Should -BeNullOrEmpty
			$adtSession.NXT.ManagedApplications.Identifier | Should -Contain "$($keyPrefix)_podman"
		}

		It 'Should prefer the application that matches the manifest' {
			Set-TestDetection (New-TestCorrelator 'Podman Desktop' 'Red Hat')
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop'
			Add-TestKey 'Manifest' 'Something else' 'Somebody'
			Resolve-TestInstallation
			$adtSession.NXT.Detection.Application.PSChildName | Should -Be "$($keyPrefix)_Manifest"
		}

		It 'Should report a different version' {
			Set-TestDetection (New-TestCorrelator 'Podman Desktop' 'Red Hat')
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop' '0.9'
			Resolve-TestInstallation
			$adtSession.NXT.Detection.VersionStatus | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
		}

		It 'Should not hide the application if this is not configured' {
			Set-TestDetection (New-TestCorrelator 'Podman Desktop' 'Red Hat')
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop'
			Resolve-TestInstallation
			$adtSession.NXT.Detection.Hide = $false
			$adtSession.NXT.LastRunHookPoint = [PSADTNXT.Deployment.DeploymentHookPoint]::CustomInstallAndReinstallAndSoftMigrationEnd
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Update-NXTWinGetDetectionStatus }
			@($adtSession.NXT.ManagedApplications | ForEach-Object { $_.Identifier }) | Should -Not -Contain "$($keyPrefix)_podman"
		}

		It 'Should find the same version that was already installed without the package' {
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop'
			Set-TestDetection (New-TestCorrelator 'Podman Desktop' 'Red Hat')
			Resolve-TestInstallation
			$adtSession.NXT.Detection.Application.PSChildName | Should -Be "$($keyPrefix)_podman"
		}

		It 'Should only use the last resort after an installation' {
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop'
			# No snapshot, as no installer was started
			$adtSession.NXT.Variables[$variableName] = [PSADTNXT.WinGet.Correlation.NxtDetectionState]::new((New-TestCorrelator 'Podman Desktop' 'Red Hat'))
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Update-NXTWinGetDetectionStatus }
			$adtSession.NXT.Detection.IsInstalled | Should -BeFalse
			Resolve-TestInstallation
			$adtSession.NXT.Detection.IsInstalled | Should -BeFalse
		}

		It 'Should fail if another version was already installed and is not updated' {
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop' '0.9'
			Set-TestDetection (New-TestCorrelator 'Podman Desktop' 'Red Hat')
			{ Resolve-TestInstallation } | Should -Throw -ErrorId 'NoApplicationFound*'
		}

		It 'Should fail if no application is similar' {
			Set-TestDetection (New-TestCorrelator 'Unrelated Product' 'Nobody')
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop'
			{ Resolve-TestInstallation } | Should -Throw -ErrorId 'NoApplicationFound*'
		}

		It 'Should not change the detection of the package script' {
			Set-TestDetection (New-TestCorrelator 'Podman Desktop' 'Red Hat')
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop'
			$adtSession.NXT.Detection.Application = $null
			$adtSession.NXT.Detection.Criteria = 'Custom'
			Resolve-TestInstallation
			$adtSession.NXT.Detection.Criteria.Identifier | Should -Be 'Custom'
			$adtSession.NXT.Detection.Application | Should -BeNullOrEmpty
		}
	}

	Context 'When storing the application in the package cache' {
		BeforeAll {
			[System.String]$rootPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [System.IO.Path]::GetRandomFileName())
			[System.String]$cachePath = [System.IO.Path]::Combine($rootPath, 'neo42-Install')
			[System.String]$recordPath = [System.IO.Path]::Combine($cachePath, 'neo42WingetCorrelation.json')
			[System.Reflection.FieldInfo]$directoryField = $adtSession.NXT.Package.GetType().GetField('<Directory>k__BackingField', [System.Reflection.BindingFlags]'Instance, NonPublic')
			[System.Collections.Hashtable]$original = @{
				Directory   = $adtSession.NXT.Package.Directory
				IsCached    = $adtSession.NXT.IsCached
				Enabled    = $adtSession.NXT.Detection.Enabled
				Criteria   = $adtSession.NXT.Detection.Criteria
				Application = $adtSession.NXT.Detection.Application
			}
			$directoryField.SetValue($adtSession.NXT.Package, [System.IO.DirectoryInfo]$rootPath)
		}
		BeforeEach {
			$null = [System.IO.Directory]::CreateDirectory($cachePath)
			$adtSession.NXT.Variables[$variableName] = [PSADTNXT.WinGet.Correlation.NxtDetectionState]::new((New-TestCorrelator 'Podman Desktop' 'Red Hat'))
			Add-TestKey 'podman' 'Podman Desktop' 'Podman Desktop'
			$adtSession.NXT.IsCached = $true
			$adtSession.NXT.Detection.Enabled = $true
			$adtSession.NXT.Detection.Criteria = $null
			$adtSession.NXT.Detection.Application = Get-NXTApplication -Identifier "$($keyPrefix)_podman" | Select-Object -First 1
		}
		AfterEach {
			Remove-TestKey
			Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
		}
		AfterAll {
			$directoryField.SetValue($adtSession.NXT.Package, $original.Directory)
			$null = $adtSession.NXT.Variables.Remove($variableName)
			$adtSession.NXT.IsCached = $original.IsCached
			$adtSession.NXT.Detection.Criteria = $original.Criteria
			$adtSession.NXT.Detection.Enabled = $original.Enabled
			$adtSession.NXT.Detection.Application = $original.Application
		}

		It 'Should find the stored application again' {
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Export-NXTWinGetCorrelation }
			$recordPath | Should -Exist
			$application = InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Import-NXTWinGetCorrelation -ADTSession (Get-ADTSession) }
			$application.PSChildName | Should -Be "$($keyPrefix)_podman"
		}

		It 'Should not find the stored application after it was removed' {
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Export-NXTWinGetCorrelation }
			Remove-TestKey
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Import-NXTWinGetCorrelation -ADTSession (Get-ADTSession) } | Should -BeNullOrEmpty
		}

		It 'Should ignore a record with <Description>' -ForEach @(
			@{ Description = 'invalid JSON'; Content = '{ "Store":' }
			@{ Description = 'no identifier'; Content = '{ "Store": "ARP64" }' }
			@{ Description = 'an unknown store'; Content = '{ "Store": "Unknown", "Identifier": "x" }' }
		) {
			[System.IO.File]::WriteAllText($recordPath, $Content)
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Import-NXTWinGetCorrelation -ADTSession (Get-ADTSession) } | Should -BeNullOrEmpty
		}

		It 'Should not store anything <Description>' -ForEach @(
			@{ Description = 'without a package cache'; Prepare = { $adtSession.NXT.IsCached = $false } }
			@{ Description = 'without a detected application'; Prepare = { $adtSession.NXT.Detection.Application = $null } }
			@{ Description = 'if the package script defined its own detection'; Prepare = { $adtSession.NXT.Detection.Criteria = 'Custom' } }
		) {
			. $Prepare
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Export-NXTWinGetCorrelation }
			$recordPath | Should -Not -Exist
		}
	}
}
