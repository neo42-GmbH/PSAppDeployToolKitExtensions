BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'Import-NXTPackageConfig' {
	BeforeAll {
		[System.String]$rootPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [System.IO.Path]::GetRandomFileName())
		$null = [System.IO.Directory]::CreateDirectory($rootPath)
		[System.String]$legacyTemplate = [System.IO.File]::ReadAllText("$PSScriptRoot\..\..\..\samples\neo42PackageConfig.empty.legacy.json")

		function Import-LegacyConfig {
			param (
				[System.Collections.Hashtable]
				$Values
			)
			$config = $legacyTemplate | ConvertFrom-Json
			$config.ScriptDate = $config.LastChange = '01/12/2026'
			$config.AppVendor = 'neo42'
			$config.AppName = 'Pester Legacy Package'
			$config.AppVersion = '1.0'
			$config.PackageGUID = '{42000000-0000-0000-0000-0000000000B1}'
			$config.UninstallKey = 'NxtPesterLegacyPackage'
			$config.UninstallDisplayName = 'neoPackage $($global:PackageConfig.AppVendor) $($global:PackageConfig.AppName) $($global:PackageConfig.AppVersion)'
			$config.DisplayNamesToExcludeFromAppSearches = @('$($global:PackageConfig.UninstallDisplayName)')
			foreach ($value in $Values.GetEnumerator()) {
				$config.$($value.Key) = $value.Value
			}
			[System.IO.File]::WriteAllText("$rootPath\neo42PackageConfig.json", ($config | ConvertTo-Json -Depth 10))

			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions' -Parameters @{ Directory = $rootPath } -ScriptBlock {
				Import-NXTPackageConfig -ScriptDirectory $Directory -SetupCfg (Get-ADTSession).NXT.SetupCfg
			}
		}
	}

	AfterAll {
		Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
	}

	Context 'When importing the version match mode of a PSD1 configuration' {
		BeforeAll {
			function Import-Psd1Config {
				param (
					[System.String]
					$Detection
				)
				[System.String]$directory = [System.IO.Path]::Combine($rootPath, 'psd1')
				$null = [System.IO.Directory]::CreateDirectory($directory)
				[System.IO.File]::WriteAllText("$directory\neo42PackageConfig.psd1", "@{ ConfigVersion = '2025.12.01.0'; Package = @{ GUID = '{42000000-0000-0000-0000-0000000000B2}'; Vendor = 'neo42'; Name = 'Pester'; Version = '1.0' }; Detection = @{ Enabled = `$true; $Detection } }")
				InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions' -Parameters @{ Directory = $directory } -ScriptBlock {
					Import-NXTPackageConfig -ScriptDirectory $Directory -SetupCfg (Get-ADTSession).NXT.SetupCfg
				}
			}
		}

		It 'Should read [<Detection>] as <Expected>' -ForEach @(
			@{ Detection = ''; Expected = 'Exact' }
			@{ Detection = "VersionMatchMode = 'Exact'"; Expected = 'Exact' }
			@{ Detection = "VersionMatchMode = 'TargetPrecision'"; Expected = 'TargetPrecision' }
		) {
			(Import-Psd1Config -Detection $Detection).Detection.VersionMatchMode | Should -Be ([PSADTNXT.Application.VersionMatchMode]$Expected)
		}

		It 'Should throw for an unknown mode' {
			{ Import-Psd1Config -Detection "VersionMatchMode = 'Unknown'" } | Should -Throw
		}
	}

	Context 'When translating a legacy configuration with quotes' {
		It 'Should exclude the package entry from the detection if vendor and name are [<Name>]' -ForEach @(
			@{ Name = 'Tool' }
			@{ Name = "Sid's Tool" }
			@{ Name = "Cap$([System.Char]0x2019)n Proto" }
			@{ Name = "$([System.Char]0x2018)quoted$([System.Char]0x2019) $([System.Char]0x201A)low$([System.Char]0x201B)" }
		) {
			$config = Import-LegacyConfig -Values @{ AppVendor = $Name; AppName = $Name }
			[System.Object[]]$applications = @(
				[PSCustomObject]@{ DisplayName = "neoPackage $Name $Name 1.0" }
				[PSCustomObject]@{ DisplayName = $Name }
			)
			$result = @($applications | Where-Object -FilterScript $config.Detection.Criteria.Filter)
			$result | Should -HaveCount 1
			$result[0].DisplayName | Should -BeExactly $Name
		}

		It 'Should find the application by display name [<Name>]' -ForEach @(
			@{ Name = "Sid's Tool"; ContainsWildCards = $false }
			@{ Name = "Cap$([System.Char]0x2019)n Proto"; ContainsWildCards = $false }
			@{ Name = "Cap$([System.Char]0x2019)n*"; ContainsWildCards = $true }
		) {
			$config = Import-LegacyConfig -Values @{ UninstallKey = $Name; UninstallKeyIsDisplayName = $true; UninstallKeyContainsWildCards = $ContainsWildCards }
			[PSCustomObject]@{ DisplayName = $Name.Replace('*', ' Proto') } | Where-Object -FilterScript $config.Detection.Criteria.Filter | Should -Not -BeNullOrEmpty
			[PSCustomObject]@{ DisplayName = 'Other Tool' } | Where-Object -FilterScript $config.Detection.Criteria.Filter | Should -BeNullOrEmpty
		}
	}

	Context 'When translating the processes to close of a legacy configuration' {
		It 'Should translate the name [<Name>] to [<Expected>]' -ForEach @(
			@{ Name = 'notepad'; Expected = 'notepad' }
			@{ Name = 'C:\Vendor\App.exe'; Expected = 'C:\Vendor\App.exe' }
			@{ Name = '$($global:ProgramFilesDir)\Vendor\App.exe'; Expected = "$env:ProgramFiles\Vendor\App.exe" }
			@{ Name = '$envWinDir\$($global:PackageConfig.AppVendor).exe'; Expected = "$env:windir\neo42.exe" }
			@{ Name = 'App`$1.exe'; Expected = 'App$1.exe' }
		) {
			$config = Import-LegacyConfig -Values @{ AppArch = 'x64'; AppKillProcesses = @(@{ Name = $Name; Description = '' }) }
			$config.CloseProcesses | Should -HaveCount 1
			$config.CloseProcesses[0].Name | Should -BeExactly $Expected
		}
	}

	Context 'When translating exit codes of a legacy configuration' {
		It 'Should translate the value [<Value>] of <Property>' -ForEach @(
			@{ Property = 'AcceptedInstallExitCodes'; Value = '3221225477,3221226505'; Section = 'Installation'; Target = 'SuccessCodes'; Expected = -1073741819, -1073740791 }
			@{ Property = 'AcceptedInstallExitCodes'; Value = '0, 1223 ,-5'; Section = 'Installation'; Target = 'SuccessCodes'; Expected = 0, 1223, -5 }
			@{ Property = 'AcceptedInstallExitCodes'; Value = '4294967295'; Section = 'Installation'; Target = 'SuccessCodes'; Expected = @(-1) }
			@{ Property = 'AcceptedInstallRebootCodes'; Value = '3010,3221225477'; Section = 'Installation'; Target = 'RebootCodes'; Expected = 3010, -1073741819 }
			@{ Property = 'AcceptedUninstallExitCodes'; Value = '3221225477'; Section = 'Uninstallation'; Target = 'SuccessCodes'; Expected = @(-1073741819) }
			@{ Property = 'AcceptedUninstallRebootCodes'; Value = '3221225477'; Section = 'Uninstallation'; Target = 'RebootCodes'; Expected = @(-1073741819) }
		) {
			$config = Import-LegacyConfig -Values @{ $Property = $Value }
			$config.Deployment.$Section.$Target | Should -Be $Expected
		}

		It 'Should ignore the exit code if <Property> contains a wildcard' -ForEach @(
			@{ Property = 'AcceptedInstallExitCodes'; Section = 'Installation' }
			@{ Property = 'AcceptedUninstallExitCodes'; Section = 'Uninstallation' }
		) {
			$config = Import-LegacyConfig -Values @{ $Property = '0, *' }
			$config.Deployment.$Section.IgnoreExitCodes | Should -BeTrue
			$config.Deployment.$Section.SuccessCodes | Should -Be 0
		}

		It 'Should name the invalid value [<Value>] in the exception' -ForEach @(
			@{ Value = '4294967296' }
			@{ Value = '-2147483649' }
			@{ Value = 'abc' }
		) {
			{ Import-LegacyConfig -Values @{ AcceptedInstallExitCodes = "0,$Value" } } | Should -Throw -ExpectedMessage "*$Value*AcceptedInstallExitCodes*"
		}
	}
}
