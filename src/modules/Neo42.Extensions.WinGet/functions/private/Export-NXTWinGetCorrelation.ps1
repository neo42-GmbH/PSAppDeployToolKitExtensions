function Export-NXTWinGetCorrelation {
	<#
	.SYNOPSIS
	Stores the installed application in the package cache, so the package can find it again to uninstall it.
	.DESCRIPTION
	This function is called at the end of a successful deployment. The package cache is rebuilt by every installation, so the record has to be written afterwards.
	Errors are only logged, because the application is already installed. Without a record, the application is detected by the WinGet manifest.
	#>
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
			if (-not (Get-NXTWinGetDetectionState -ADTSession $adtSession) -or
				-not $adtSession.NXT.DeploymentType.IsInstall -or
				-not $adtSession.NXT.IsCached -or
				-not $adtSession.NXT.Detection.Application
			) {
				return
			}

			[PSADT.Types.InstalledApplication]$application = $adtSession.NXT.Detection.Application
			[System.String]$recordPath = [System.IO.Path]::Combine($adtSession.NXT.Package.Directory.FullName, 'neo42-Install', [PSADTNXT.WinGet.Correlation.NxtCorrelationRecord]::FileName)
			[PSADTNXT.WinGet.Correlation.NxtCorrelationRecord]::FromApplication($application).Save($recordPath)
			Write-ADTLogEntry -Message "Stored the installed application [$($application.DisplayName)] with the key [$($application.PSChildName)] in the package cache for the uninstallation."
		}
		catch {
			Write-ADTLogEntry -Severity Warning -Message "The installed application could not be stored in the package cache. The uninstallation will rely on the WinGet manifest. Error: [$($_.Exception.Message)]"
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
