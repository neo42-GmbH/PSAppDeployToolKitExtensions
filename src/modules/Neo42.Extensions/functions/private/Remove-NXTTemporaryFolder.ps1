function Remove-NXTTemporaryFolder {
	<#
	.SYNOPSIS
	Removes the base folder of the temporary folders created by New-NXTTemporaryFolder.
	.DESCRIPTION
	Failures are logged as warnings, so the session close is not interrupted.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Internal function, no ShouldProcess required.')]
	[CmdletBinding()]
	param ()
	[System.IO.DirectoryInfo]$pathBase = [System.IO.Path]::Combine((Get-ADTEnvironmentTable).envSystemDrive + '\', 'n42Tmp')
	if (-not $pathBase.Exists) { return }
	try {
		Write-ADTLogEntry -Message "Removing temporary folder base [$($pathBase.FullName)]."
		$pathBase.Delete($true)
	}
	catch {
		Write-ADTLogEntry -Severity Warning -Message "Failed to remove temporary folder base [$($pathBase.FullName)]: $($_.Exception.Message)"
	}
}
