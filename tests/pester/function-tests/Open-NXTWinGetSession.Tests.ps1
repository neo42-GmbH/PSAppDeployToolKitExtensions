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

	Context 'When no install location is configured' {
		It 'Should throw for a portable application' {
			$adtSession.NXT.InstallLocation = $null
			{ InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions.WinGet' -ScriptBlock { Open-NXTWinGetSession } } | Should -Throw -ErrorId 'InstallLocationNotSpecified*'
		}
	}
}
