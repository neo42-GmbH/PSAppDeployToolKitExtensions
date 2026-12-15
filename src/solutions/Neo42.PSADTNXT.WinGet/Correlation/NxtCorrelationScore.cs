using System;
using System.Collections.Generic;
using System.Linq;
using PSADTNXT.WinGet.Text;

namespace PSADTNXT.WinGet.Correlation
{
	/// <summary>
	/// Scores how well the name and publisher of an application match a WinGet package.
	/// Follows the WinGet algorithm (ARPCorrelationAlgorithms.cpp, WordsEditDistanceMatchConfidenceAlgorithm), including its weights.
	/// </summary>
	public static class NxtCorrelationScore
	{
		/// <summary>The minimum score of a match.</summary>
		public const double MatchingThreshold = 0.5;

		/// <summary>The minimum difference between the best and the second best score.</summary>
		public const double MinimumDifferentiationThreshold = 0.05;

		// The weight of the name and publisher. The rest is assigned to new or updated applications.
		private const double StringMatchingWeight = 0.8;

		// The weight of the name. The rest is assigned to the publisher.
		private const double NameMatchingScoreWeight = 2.0 / 3.0;

		// The minimum score of the name, so a long publisher does not lead to a match on its own
		private const double NameMatchingScoreMinThreshold = 0.2;

		/// <summary>
		/// Calculates the score of an application.
		/// </summary>
		/// <returns>The score between 0 and 0.8 for an application that existed before, or between 0.2 and 1 for a new or updated one.</returns>
		public static double Calculate(string? packageName, string? packagePublisher, string? displayName, string? publisher, bool isNewOrUpdated)
		{
			var packageNameWords = NxtNameNormalizer.GetNameWords(packageName);
			var packagePublisherWords = NxtNameNormalizer.GetPublisherWords(packagePublisher);
			var nameWords = NxtNameNormalizer.GetNameWords(displayName);
			var publisherWords = NxtNameNormalizer.GetPublisherWords(publisher);

			var score = 0.0;
			var nameScore = GetEditDistanceScore(packageNameWords, nameWords);
			if (nameScore >= NameMatchingScoreMinThreshold)
			{
				// The publisher may be part of the name on one side only, e.g. 'Microsoft PowerToys' and 'PowerToys'
				var namePublisherScore = Math.Max(
					GetEditDistanceScore([.. packagePublisherWords, .. packageNameWords], nameWords),
					GetEditDistanceScore(packageNameWords, [.. publisherWords, .. nameWords])
				);
				var separateScore = (nameScore * NameMatchingScoreWeight) +
					(GetEditDistanceScore(packagePublisherWords, publisherWords) * (1 - NameMatchingScoreWeight));
				score = Math.Max(separateScore, namePublisherScore);
			}

			return (score * StringMatchingWeight) + (isNewOrUpdated ? 1 - StringMatchingWeight : 0);
		}

		/// <summary>
		/// Gets the similarity of two word sequences based on the number of words to add and remove, scaled to [0,1].
		/// </summary>
		private static double GetEditDistanceScore(IReadOnlyList<string> first, IReadOnlyList<string> second)
		{
			if (first.Count == 0 || second.Count == 0)
			{
				return 0;
			}

			var previous = Enumerable.Range(0, second.Count + 1).ToArray();
			for (var i = 1; i <= first.Count; i++)
			{
				var current = new int[second.Count + 1];
				current[0] = i;
				for (var j = 1; j <= second.Count; j++)
				{
					current[j] = string.Equals(first[i - 1], second[j - 1], StringComparison.Ordinal)
						? previous[j - 1]
						: 1 + Math.Min(previous[j], current[j - 1]);
				}
				previous = current;
			}

			return 1 - ((double)previous[second.Count] / (first.Count + second.Count));
		}
	}
}
