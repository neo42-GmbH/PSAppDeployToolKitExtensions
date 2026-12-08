BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'Invoke-NXTArpKeyOperation' {
	BeforeAll {
		$uninstallKeyPath = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
		$keyName = 'NxtPesterHiddenApplication'
		$markerName = [PSADTNXT.Extensions.NxtPsadtExtensions]::HIDDEN_BY_PACKAGE_VALUE

		function Get-PesterAppKey {
			$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
			$key = $baseKey.OpenSubKey("$uninstallKeyPath\$keyName")
			$baseKey.Dispose()
			return $key
		}

		function Remove-PesterApp {
			$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
			$uninstallKey = $baseKey.OpenSubKey($uninstallKeyPath, $true)
			$uninstallKey.DeleteSubKeyTree($keyName, $false)
			$uninstallKey.Dispose()
			$baseKey.Dispose()
		}

		Remove-PesterApp
		$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
		$appKey = $baseKey.CreateSubKey("$uninstallKeyPath\$keyName")
		$appKey.SetValue('DisplayName', 'neo42 Pester Hidden Application')
		$appKey.SetValue('DisplayVersion', '1.0.0')
		$appKey.Dispose()
		$baseKey.Dispose()

		# Point the session detection at the mock application and remember the original state
		$adtSession = Get-ADTSession
		$savedDetection = @{
			Enabled  = $adtSession.NXT.Detection.Enabled
			Hide     = $adtSession.NXT.Detection.Hide
			Criteria = $adtSession.NXT.Detection.Criteria
		}
		$savedManagedApplications = $adtSession.NXT.ManagedApplications.ToArray()
		$adtSession.NXT.ManagedApplications.Clear()
		$adtSession.NXT.Detection.Enabled = $true
		$adtSession.NXT.Detection.Hide = $true
		$adtSession.NXT.Detection.Criteria = [PSADTNXT.Application.NxtApplicationCriteria]::FromHashtable(@{ Store = 'ARP64'; Identifier = $keyName })
	}

	AfterAll {
		$adtSession.NXT.Detection.Enabled = $savedDetection.Enabled
		$adtSession.NXT.Detection.Hide = $savedDetection.Hide
		$adtSession.NXT.Detection.Criteria = $savedDetection.Criteria
		$adtSession.NXT.ManagedApplications.AddRange($savedManagedApplications)
		Remove-PesterApp
	}

	Context 'When hiding the detected application' {
		BeforeAll {
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions' -ScriptBlock { Invoke-NXTArpKeyOperation }
		}

		It 'Should set SystemComponent and the hidden by package marker' {
			$key = Get-PesterAppKey
			$key.GetValue('SystemComponent') | Should -Be 1
			$key.GetValue($markerName) | Should -Be $adtSession.NXT.Package.RegistryKey
			$key.Dispose()
		}

		It 'Should report the application as hidden by a package' {
			$app = Get-NXTApplication -Store ARP64 -Identifier $keyName
			$app.SystemComponent | Should -BeTrue
			$app.HiddenByPackage | Should -BeTrue
		}
	}

	Context 'When unhiding the detected application' {
		BeforeAll {
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions' -ScriptBlock { Invoke-NXTArpKeyOperation -Purge }
		}

		It 'Should remove SystemComponent and the hidden by package marker' {
			$key = Get-PesterAppKey
			$key.GetValue('SystemComponent') | Should -BeNullOrEmpty
			$key.GetValue($markerName) | Should -BeNullOrEmpty
			$key.Dispose()
		}

		It 'Should not report the application as hidden by a package' {
			(Get-NXTApplication -Store ARP64 -Identifier $keyName).HiddenByPackage | Should -BeFalse
		}
	}

	Context 'When using the Hide and Unhide methods' {
		It 'Should maintain the hidden by package marker' {
			$app = Get-NXTApplication -Store ARP64 -Identifier $keyName
			$app.Hide()
			(Get-NXTApplication -Store ARP64 -Identifier $keyName).HiddenByPackage | Should -BeTrue
			$key = Get-PesterAppKey
			$key.GetValue($markerName) | Should -Be '1'
			$key.Dispose()
			$app.Unhide()
			$key = Get-PesterAppKey
			$key.GetValue('SystemComponent') | Should -BeNullOrEmpty
			$key.GetValue($markerName) | Should -BeNullOrEmpty
			$key.Dispose()
		}
	}
}
