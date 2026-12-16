BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'Compare-NXTVersion' {
	Context 'When comparing standard version formats' {
		It 'Should return Update when Version is lower than Target' {
			Compare-NXTVersion -Version '1.2.3.4' -Target '4.3.2.1' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
		}

		It 'Should return Current when Version equals Target' {
			Compare-NXTVersion -Version '1.2.3.4' -Target '1.2.3.4' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Equal)
		}

		It 'Should return Downgrade when Version is higher than Target' {
			Compare-NXTVersion -Version '4.3.2.1' -Target '1.2.3.4' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Downgrade)
		}
	}

	Context 'When comparing partial versions' {
		It 'Should treat missing version parts as zeros' {
			Compare-NXTVersion -Version '1.2' -Target '1.2.0.0' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Equal)
			Compare-NXTVersion -Version '1.2.3' -Target '1.2.3.0' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Equal)
			Compare-NXTVersion -Version '1.2' -Target '1.2.1.0' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
		}

		It 'Should correctly compare versions with different numbers of parts' {
			Compare-NXTVersion -Version '2.0' -Target '1.9.9.9' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Downgrade)
			Compare-NXTVersion -Version '1.9.9' -Target '2.0' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
		}
	}

	Context 'When comparing complex versions' {
		It 'Should handle all versions correctly' {
			Compare-NXTVersion -Version '1.2.3.A' -Target '1.2.3.A' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Equal)
			Compare-NXTVersion -Version 'v1' -Target 'v1' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Equal)
			Compare-NXTVersion -Version '1.2-pre+build' -Target '1.2-pre+build' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Equal)
			Compare-NXTVersion -Version 'beta64' -Target 'beta64' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Equal)
		}

		It 'Should get the correct result' {
			Compare-NXTVersion -Version '1.0a' -Target '1.0b' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
			Compare-NXTVersion -Version '1.0-pre-1' -Target '1.0-pre-2' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
			Compare-NXTVersion -Version '1.0-pre0-1' -Target '1.0-pre1-0' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
		}
	}

	Context 'When using the version match mode' {
		It 'Should return <Expected> for [<Version>] and target [<Target>] with TargetPrecision' -ForEach @(
			# Additional parts and labels of the installed version are ignored
			@{ Version = '8.20.1.47112793152'; Target = '8.20.1'; Expected = 'Equal' }
			@{ Version = 'ad 9.8.5'; Target = '9.8.5'; Expected = 'Equal' }
			@{ Version = '9.8.5-beta'; Target = '9.8.5'; Expected = 'Equal' }
			@{ Version = '9.8.5'; Target = '9'; Expected = 'Equal' }
			# Everything the target specifies has to match
			@{ Version = '8.20.2'; Target = '8.20.1'; Expected = 'Downgrade' }
			@{ Version = '8.20.0.9'; Target = '8.20.1'; Expected = 'Update' }
			@{ Version = '8.20.1'; Target = '8.20.1.5'; Expected = 'Update' }
			@{ Version = '8.20.1'; Target = '8.20.1.0'; Expected = 'Equal' }
			@{ Version = '2026.07-2'; Target = '2026.07-1'; Expected = 'Downgrade' }
			@{ Version = '2026.07'; Target = '2026.07-1'; Expected = 'Downgrade' }
			@{ Version = '1.0a'; Target = '1.0b'; Expected = 'Update' }
		) {
			Compare-NXTVersion -Version $Version -Target $Target -VersionMatchMode TargetPrecision | Should -Be ([PSADTNXT.Application.VersionCompareResult]$Expected)
		}

		It 'Should compare all parts with Exact, which is the default' -ForEach @(
			@{ Version = '8.20.1.5'; Target = '8.20.1'; Expected = 'Downgrade' }
			@{ Version = 'ad 9.8.5'; Target = '9.8.5'; Expected = 'Downgrade' }
			@{ Version = '9.8.5-beta'; Target = '9.8.5'; Expected = 'Update' }
		) {
			Compare-NXTVersion -Version $Version -Target $Target | Should -Be ([PSADTNXT.Application.VersionCompareResult]$Expected)
			Compare-NXTVersion -Version $Version -Target $Target -VersionMatchMode Exact | Should -Be ([PSADTNXT.Application.VersionCompareResult]$Expected)
		}

		It 'Should throw with an invalid version match mode' {
			{ Compare-NXTVersion -Version '1.0' -Target '1.0' -VersionMatchMode 'Invalid' } | Should -Throw
		}
	}

	Context 'When handling edge cases' {
		It 'Should handle if the version parameter is empty' {
			Compare-NXTVersion -Version '' -Target '1.0' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
			Compare-NXTVersion -Version '1.0' -Target '' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Downgrade)
		}
	}

	Context 'When using pipeline input' {
		It 'Should accept version from pipeline' {
			'1.2.3.4' | Compare-NXTVersion -Target '4.3.2.1' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
		}

		It 'Should work with aliased parameter names' {
			$versionObject = [PSCustomObject]@{
				DetectedVersion = '1.2.3.4'
			}
			$versionObject | Compare-NXTVersion -Target '4.3.2.1' | Should -Be ([PSADTNXT.Application.VersionCompareResult]::Update)
		}
	}
}
