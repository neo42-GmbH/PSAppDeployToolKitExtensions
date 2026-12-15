function Add-NXTWinGetUpgradeArgument {
	<#
	.SYNOPSIS
	Adds the upgrade switches of the WinGet manifest to the install arguments, if an older version of the application is installed.
	.DESCRIPTION
	Called by the deployment hooks right before the installation. If the old version was uninstalled before, the installation is no upgrade.
	#>
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
			if (-not $adtSession.NXT.Variables.ContainsKey($script:InstallArgumentsVariableName)) { return }

			[PSADTNXT.WinGet.Configuration.NxtInstallArguments]$arguments = $adtSession.NXT.Variables[$script:InstallArgumentsVariableName]
			[PSADTNXT.Deployment.NxtInstallationDetection]$detection = $adtSession.NXT.Detection
			if (-not $arguments.HasUpgradeSwitches -or
				-not $detection.IsInstalled -or
				-not $detection.Application -or
				$detection.VersionStatus -ne [PSADTNXT.Application.VersionCompareResult]::Update -or
				-not (Get-NXTApplication -Store $detection.Application.Store -Identifier $detection.Application.PSChildName)
			) {
				return
			}

			if ($adtSession.NXT.Install.Arguments -cne $arguments.GetArguments($false)) {
				Write-ADTLogEntry -Message 'The package script changed the install arguments. Not adding the upgrade switches of the WinGet manifest.'
				return
			}

			$adtSession.NXT.Install.Arguments = $arguments.GetArguments($true)
			Write-ADTLogEntry -Message "Using the install arguments [$($adtSession.NXT.Install.Arguments)] to upgrade the application."
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
