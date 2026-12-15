using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using PSADTNXT.Application;

namespace PSADTNXT.Deployment.Configuration
{
	public partial record NxtApplicationDetectionModel : IValidatableObject
	{
		public bool Enabled { get; set; }

		public string? Version { get; set; }

		public bool UsePackageVersion { get; set; }

		public VersionMatchMode VersionMatchMode { get; set; } = VersionMatchMode.Exact;

		public bool Hide { get; set; } = true;

		public NxtApplicationCriteriaModel? Criteria { get; set; }

		public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
		{
			var results = new List<ValidationResult>();
			if (Criteria != null)
			{
				_ = Validator.TryValidateObject(Criteria, new ValidationContext(Criteria), results, true);
			}
			return results;
		}
	}
}
