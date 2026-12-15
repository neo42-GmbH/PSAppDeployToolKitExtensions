BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'Test-NXTSoftMigration' {
	BeforeAll {
		$adtSession = Get-ADTSession
		$detection = $adtSession.NXT.Detection
		$softMigration = $adtSession.NXT.SoftMigration
		$original = @{
			Enabled = $detection.Enabled; Criteria = $detection.Criteria; IsInstalled = $detection.IsInstalled; Application = $detection.Application
			VersionStatus = $detection.VersionStatus; VersionMatchMode = $detection.VersionMatchMode; Mode = $softMigration.Mode; Version = $softMigration.Version; Result = $softMigration.Result
		}
		$keyPath = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\NxtPesterSoftMigration'
		$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
		$appKey = $baseKey.CreateSubKey($keyPath)
		$appKey.SetValue('DisplayName', 'neo42 Pester Soft Migration')

		$detection.Enabled = $true
		$detection.Criteria = [PSADTNXT.Application.NxtApplicationCriteria]@{ Store = 'ARP64'; Identifier = 'NxtPesterSoftMigration' }
		$softMigration.Mode = 'Detection'
		$softMigration.Result = $null
	}

	AfterAll {
		$appKey.Dispose()
		$baseKey.DeleteSubKeyTree($keyPath, $false)
		$baseKey.Dispose()
		foreach ($name in 'Enabled', 'Criteria', 'IsInstalled', 'Application', 'VersionStatus', 'VersionMatchMode') { $detection.$name = $original[$name] }
		foreach ($name in 'Mode', 'Version', 'Result') { $softMigration.$name = $original[$name] }
	}

	Context 'When comparing the detected version with the required version' {
		It 'Should return <Expected> for installed [<Installed>] and required [<Required>] using <Mode>' -ForEach @(
			@{ Installed = '2.0'; Required = '2.0'; Mode = 'Exact'; Expected = $true }
			@{ Installed = '2.1'; Required = '2.0'; Mode = 'Exact'; Expected = $true }
			@{ Installed = '1.9'; Required = '2.0'; Mode = 'Exact'; Expected = $false }
			@{ Installed = '2.0-4'; Required = '2.0'; Mode = 'Exact'; Expected = $false }
			@{ Installed = '2.0-4'; Required = '2.0'; Mode = 'TargetPrecision'; Expected = $true }
			@{ Installed = '2.1'; Required = '2.0'; Mode = 'TargetPrecision'; Expected = $true }
			@{ Installed = '1.9'; Required = '2.0'; Mode = 'TargetPrecision'; Expected = $false }
		) {
			$appKey.SetValue('DisplayVersion', $Installed)
			$softMigration.Version = [PSADTNXT.Application.NxtVersion]::new($Required)
			$detection.VersionMatchMode = $Mode
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions' -ScriptBlock { Test-NXTSoftMigration -Scope Detection } | Should -Be $Expected
		}
	}
}