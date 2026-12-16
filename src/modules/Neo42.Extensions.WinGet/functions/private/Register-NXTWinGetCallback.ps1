function Register-NXTWinGetCallback {
	<#
	.SYNOPSIS
	Adds the functions of this module to the deployment hooks.
	.DESCRIPTION
	The detection status is updated at the same points at which the toolkit updates it with its default detection, and additionally after the uninstallation of an old version.
	The callbacks of the package script are already registered, so -Prepend runs before them and the others run after them.
	#>
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			if ($script:Hooked) { return }

			[System.Management.Automation.CommandInfo]$updateStatus = $script:CommandTable.'Update-NXTWinGetDetectionStatus'
			Add-NXTDeploymentCallback -Callback $updateStatus -Prepend -HookPoint CustomInstallAndReinstallAndSoftMigrationBegin, CustomReinstallPostUninstall, CustomUninstallEnd
			Add-NXTDeploymentCallback -Callback $updateStatus -HookPoint @(
				'CustomBegin'
				'CustomSoftMigrationBegin'
				'CustomInstallAndReinstallPreInstallAndReinstall'
				'CustomInstallAndReinstallAndSoftMigrationEnd'
				'CustomUninstallEnd'
			)
			# Requires the current detection status. The applications are closed after this hook point.
			Add-NXTDeploymentCallback -Callback $script:CommandTable.'Add-NXTWinGetCloseProcess' -HookPoint CustomBegin
			Add-NXTDeploymentCallback -Callback $script:CommandTable.'Add-NXTWinGetUpgradeArgument' -HookPoint CustomReinstallPreInstall
			Add-NXTDeploymentCallback -Callback $script:CommandTable.'Save-NXTWinGetSnapshot' -HookPoint CustomInstallBegin, CustomReinstallPreInstall
			Add-NXTDeploymentCallback -Callback $script:CommandTable.'Resolve-NXTWinGetInstallation' -Prepend -HookPoint CustomInstallAndReinstallEnd
			Add-NXTDeploymentCallback -Callback $script:CommandTable.'Export-NXTWinGetCorrelation' -HookPoint CustomEnd

			$script:Hooked = $true
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
