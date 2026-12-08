function Get-NXTMethodFilter {
	<#
	.SYNOPSIS
	Gets the filter expression for the specified deployment method.
	.DESCRIPTION
	Returns nothing for deployment methods that cannot be identified, and for AppX without a PackageFamilyName.
	.PARAMETER DeploymentMethod
	The deployment method to get the filter expression for.
	.PARAMETER PackageFamilyName
	The PackageFamilyName of the package. Only used for AppX.
	#>
	[OutputType([System.String])]
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[PSADTNXT.Deployment.DeploymentMethod]
		$DeploymentMethod,
		[ValidateScript({ [System.String]::IsNullOrWhiteSpace($_) -or $_ -match '^[\w.-]{3,50}_[a-hj-km-np-tv-z0-9]{13}' })]
		[AllowEmptyString()]
		[AllowNull()]
		[System.String]
		$PackageFamilyName
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			switch ($DeploymentMethod) {
				([PSADTNXT.Deployment.DeploymentMethod]::MSI) { return '$_.WindowsInstaller' }
				([PSADTNXT.Deployment.DeploymentMethod]::Burn) { return '$_.BurnInstaller' }
				([PSADTNXT.Deployment.DeploymentMethod]::InnoSetup) { return '$_.InnoSetupInstaller' }
				([PSADTNXT.Deployment.DeploymentMethod]::AppX) {
					if (-not [System.String]::IsNullOrWhiteSpace($PackageFamilyName)) {
						return "`$_.PSChildName -like '$($PackageFamilyName.Split('_')[0])_*_$($PackageFamilyName.Split('_')[-1])'"
					}
				}
			}
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
