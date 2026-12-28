# One-rep max estimation: rule and evidence

How the app turns a set (weight, reps, RPE) into an estimated 1RM (e1RM), which sets count, and what the evidence says. Researched 18 Dec 2026.

## Rule

**A set without a weight has no estimate.** An assisted (negative) weight has one of its own, see [Assisted weights](#assisted-weights).

1. **Effective reps** = `reps + min(max(10 - RPE, 0), 4)`. A set with no rating counts its bare reps (treated as RIR 0).
2. **Above 15 effective reps: no estimate.** The set is left out of every 1RM number, never shortened. 15 effective reps is included. It still counts for volume and heaviest weight.
3. **1 effective rep: e1RM = weight** (a single at RPE 10 is the max).
4. **2 to 15 effective reps: one formula, Wathen (1994).**

```
e1RM = weight / ((48.8 + 53.8 * e^(-0.075 * effectiveReps)) / 100)
```

Dart (`analytics.dart`):

```dart
const double maxOneRmReps = 15;

double? oneRmOf({required double weight, required double reps, double? rpe}) {
  final effective = effectiveRepsOf(reps, rpe);
  if (weight == 0 || effective > maxOneRmReps) return null;
  return weight < 0
      ? weight / wathen1rm(weight: 1, reps: effective)
      : wathen1rm(weight: weight, reps: effective);
}
```

One formula for the whole range 2 to 15. No per-range mix. Example boundaries:

- 12 reps at RPE 7: 3 in reserve, so 15 effective reps, included.
- 13 reps at RPE 7: 16 effective reps, excluded.
- 15 unrated reps: 15 effective reps, included.
- 16 unrated reps: 16 effective reps, excluded.

## Assisted weights

An assisted weight is the help a machine gave, stored below zero. Its 1RM is the help needed for one rep, which is less than for many. Wathen's curve gives the share of a 1RM that can be lifted for some reps, and the app **multiplies the help by that share** instead of dividing by it:

```
helpForOneRep = help * (48.8 + 53.8 * e^(-0.075 * effectiveReps)) / 100
```

30 of help for 10 reps reads 22.3 for one. Dividing, as for a lifted weight, would read 40: more help for fewer reps, which is backwards.

**This is a rule of thumb of ours, not a published formula.** The exact calculation needs the body weight `B`. What was lifted is `B - help`, so the help for one rep is `B - (B - help) / share`. The app does not ask for a body weight, so it cannot do that. What the rule does and does not get right, compared with it:

- **It is careful while the help is at most half the body weight.** It then never reads stronger than the exact calculation (it holds up to `B / (1 + share)`, which is 50 to 60% of `B`), and often much weaker: at 80 kg, 14 kg of help for 10 reps works out to about 9 kg *added* for one rep, where the app reads 10.4 kg of help.
- **With more help than that it reads too strong**, by 7.7 kg for 70 kg of help and 10 reps at 100 kg.
- **It counts reps for less than they are worth.** Less help for fewer reps can read as progress where the exact calculation sees none. Sets of about the same reps compare well.
- **It never reaches zero.** Whether someone needs no help at all is what cannot be known without the body weight.

The graphs say it is rough. Such sets have no volume: help times reps is not what was lifted, and grows as someone gets weaker. They do not measure machines against each other either ([gym factors](./06_gym-factors.md)). An exercise only ever done with help is shown without volume, with the least help in its place; one set with a weight above zero brings volume back.

## Why one formula, not a mix

Seven published formulas at the same weight, as multipliers of the weight:

| Reps | Wathen | Epley | Brzycki | Lander | Mayhew | Lombardi | O'Conner | Spread |
|---|---|---|---|---|---|---|---|---|
| 2 | 1.051 | 1.067 | 1.029 | 1.042 | 1.114 | 1.072 | 1.050 | 8.3% |
| 5 | 1.166 | 1.167 | 1.125 | 1.137 | 1.190 | 1.175 | 1.125 | 5.8% |
| 8 | 1.277 | 1.267 | 1.241 | 1.251 | 1.263 | 1.231 | 1.200 | 6.4% |
| 10 | 1.347 | 1.333 | 1.333 | 1.341 | 1.309 | 1.259 | 1.250 | 7.8% |
| 12 | 1.415 | 1.400 | 1.440 | 1.444 | 1.354 | 1.282 | 1.300 | 12.6% |
| 14 | 1.479 | 1.467 | 1.566 | 1.565 | 1.397 | 1.302 | 1.350 | 20.3% |
| 15 | 1.509 | 1.500 | 1.636 | 1.633 | 1.417 | 1.311 | 1.375 | 24.8% |
| 20 | 1.645 | 1.667 | 2.118 | 2.089 | 1.512 | 1.349 | 1.500 | 56.9% |

- Epley and Wathen differ by at most **1.4%** from 2 to 12 effective reps and by only **0.6%** at 15. The measured 1RM test itself has a median test-retest CV of **4.2%** ([Grgic 2020](https://pubmed.ncbi.nlm.nih.gov/32681399/), 32 studies, pooled n = 1595). A 1% formula gap is invisible next to that.
- With ratings included, a 12-rep set at RPE 8 is 14 effective reps and a 12-rep set at RPE 7 is 15 effective reps. Wathen and Epley still agree at both.
- The wide spread at 14 and 15 comes from Brzycki and Lander rising steeply while Mayhew, Lombardi and O'Conner flatten. No peer-reviewed study shows one of those formulas is more accurate than Wathen at this end of the range, so the app keeps the single smooth curve that stays closest to Epley across it.
- Above 15 the formulas disagree by more than 25% and there is no agreement left to choose from, which is why the answer there is "no estimate", not "another formula".
- Validation studies do not rank formulas mainly by rep count. They rank them by **exercise**: LeSuer et al. (1997) tested seven equations on 67 untrained college students in the bench press, squat and deadlift. All correlated r > 0.95, and all read low on the deadlift by about 9 to 14%; Epley had the lowest error on the squat (about 3%) and Mayhew was among the closest on the bench ([LeSuer 1997](https://scholar.google.com/scholar_lookup?journal=J+Strength+Cond+Res&title=The+accuracy+of+prediction+equations+for+estimating+1-RM+performance+in+the+bench+press%2C+squat%2C+and+deadlift&author=DA+LeSuer&author=JH+McCormick&author=JL+Mayhew&author=RL+Wasserstein&author=MD+Arnold&volume=11&publication_year=1997&pages=211-213)). That is a reason for exercise-specific care, not for a rep-range mix.

## RPE and RIR: add reserve reps, then the formula

Do not keep a separate performance table. **Add the reps in reserve to the reps, then apply one formula.**

The Tuchscherer / Reactive Training Systems (RTS) chart is the table people use. Its own rule is that reps plus reps in reserve decide the percentage. Compare that chart with Wathen run on effective reps:

| Effective reps | RTS chart | Wathen | Gap |
|---|---|---|---|
| 2 | 95.5% | 95.1% | 0.4 pp |
| 5 | 86.3% | 85.8% | 0.5 pp |
| 7 (5 reps at RPE 8) | 81.1% | 80.6% | 0.5 pp |
| 10 | 73.9% | 74.2% | 0.3 pp |
| 12 | 69.6% | 70.7% | 1.1 pp |
| 14 (12 reps at RPE 8) | 67.6% | 67.6% | 0.0 pp |

The RTS numbers are the current chart as tabulated at [bingemind.com/rpe-chart](https://bingemind.com/rpe-chart) (secondary source; the original chart is Tuchscherer's). The two agree to within **1.1 percentage points everywhere measured from 2 to 14 effective reps**. The RTS chart is effectively the Wathen curve on effective reps, rounded. A formula is continuous, needs no table lookup and no range cut-off, so use it.

**How reliable the rating is:**

- **Near failure (1 to 3 RIR): good, within about 1 rep.** In 2023, Refalo, Remmert, Helms and others tested resistance-trained men and women on the barbell bench press: absolute RIR error **0.65 ± 0.78 reps**, raw error -0.17 ± 1.00 reps, at 1 and 3 RIR ([Refalo 2023](https://www.researchgate.net/publication/375687905_Accuracy_of_Intraset_Repetitions-in-Reserve_Predictions_During_the_Bench_Press_Exercise_in_Resistance-Trained_Male_and_Female_Subjects)).
- **Accuracy falls as reps rise and load falls.** A 2025 systematic review of 26 studies found accuracy greater closer to muscle failure and at higher loads, and falling as rep count increases ([Russo 2025](https://www.rdpc.uevora.pt/bitstream/10174/39438/1/2025%20Russo%20et%20al.%20Factors%20influencing%20the%20accuracy%20of%20the%20repetition%20in%20reserve%20scale%20in%20resistance%20training%20%20a%20systematic%20review.pdf)).
- **A long set makes the rating worse.** In 25 trained men doing squats at 70% 1RM, the average set to failure was 16 ± 4 reps. Mean RIR error was 2.05 ± 1.73 reps when the set was called at RPE 9, 3.65 ± 2.46 at RPE 7, and 5.15 ± 2.92 at RPE 5. More total reps and being farther from failure both predicted greater error, while training age did not ([Zourdos 2021](https://pubmed.ncbi.nlm.nih.gov/30747900/)). At 12 reps called RPE 7, an average rating error near 3.6 reps is larger than the 3-rep reserve being added.
- **Sets far from failure say little.** One rep of error shifts a 12-rep estimate by about 2%; at 3 to 4 RIR the rating is still usable, beyond that it is not. That is why RIR is capped at 4 (`maxRepsInReserve`).
- **Exercise does not change rating accuracy**, but upper-body lifts are rated better than lower-body ones (Russo 2025; Remmert et al. found no exercise effect, p = 0.688, [Remmert 2023](https://journals.sagepub.com/doi/10.1177/00315125231169868)).
- **Unrated sets are assumed to be taken to failure.** Most working sets are not, so an unrated set's estimate reads high by roughly 5% if the true reserve was 2 reps. The app has no better information for an unrated set; treat it as an upper bound, not a measurement.

## The 15-effective-rep cut-off

The evidence supports **15 effective reps as the outer edge** of a rough estimate. It does not support 16 or more. The most accurate zone is lower, around 5 to 10 reps. The app uses **15**, inclusive, for this reason and with this cost.

- **Direct 15-rep prediction is the least reliable range tested.** Beia et al. (2024) tested 40 trained older adults (73 ± 8 years) with osteopenia or osteoporosis on seven resistance machines, comparing 1RM with sets to fatigue in the 5 to 8, 9 to 12 and 13 to 16 rep ranges. The 1RM test-retest CV was **3.3 to 5.4%**. Prediction error rose with the rep range: about **3.7 to 6.9%** from the 5 to 8 range, about **4.4 to 9.9%** from the 10-rep range, and about **5.7 to 13.9%** from the 15-rep range. The authors called the 13 to 16 range inconsistent and unreliable for several exercises and recommended 5 to 8 reps to failure ([Beia 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC11435939/)). This is a machine-based older-adult cohort, but it is the closest direct test of 15-rep predictions.
- **Formulas are validated up to about 10 to 12.** Reynolds et al. tested 70 adults (34 men, 36 women, 18 to 69 years) at 1, 5, 10 and 20RM on the bench press and leg press. R² fell as reps rose: bench **0.993, 0.976, 0.955**; leg press **0.974, 0.933, 0.915** for 5, 10 and 20RM. The load drop became nonlinear with reps (bench SEE 2.6 kg linear vs about 2.2 kg nonlinear; leg press 11.0 kg linear vs 2.6 kg nonlinear), and the authors advise **no more than 10 reps** in linear equations ([Reynolds 2006](https://www.unm.edu/~rrobergs/478RMStrengthPrediction.pdf)).
- **The load-rep relationship is exercise- and person-specific.** The 2024 meta-regression by Nuzzo et al. pooled about 950 rep-to-failure tests from over 7,000 people. Exercise type mattered; sex, age and training status barely did. Inter-individual variation in reps grew as the load got lighter. Hoeger's leg press data illustrate the size: trained women did 22.4 ± 10.7 reps at 80% 1RM, 57.3 ± 27.9 at 60%, 146.1 ± 66.9 at 40% ([Nuzzo 2024](https://ro.ecu.edu.au/ecuworks2022-2026/3100), [Zourdos review](https://www.strongerbyscience.com/reps-percentage)).
- **A generic table is already off by about 3 reps at 60% 1RM** (about 19 reps). In 19 trained men, Qin et al. found the generic %1RM-reps table overestimated reps left by **2.8 reps at 60% 1RM** and 0.6 reps at 80% ([Qin 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC11934800)). The error grows as the load drops.
- **The chart everyone uses stops at 12 reps.** The Tuchscherer / RTS chart ends at 12 reps, and Tuchscherer's own advice is to build a personal chart from your own low-rep maxima because lifters differ.
- **A measured 1RM varies by 4.2%** between sessions (Grgic 2020). At the 15-effective-rep edge, model spread and rating error are larger than the noise of the very number the app is trying to estimate.

**Why 15 and not 12:** 15 is the outer boundary the research can support, and it keeps a common set such as 12 reps at RPE 7 (3 in reserve) in the estimate. It is deliberately more permissive than the conservative 12 cut-off: 13 to 15 effective reps is a low-confidence zone, accurate enough to be useful but not a measurement. Above 15, the evidence no longer supports a generic estimate, so the app drops those sets instead of shortening them.

Note the practical costs:

- A 12-rep set rated RPE 8 (2 in reserve) is 14 effective reps and is included under this rule. It is still less trustworthy than a 6-rep set.
- A 13-rep set rated RPE 7 (3 in reserve) is 16 effective reps and drops. That is the intended edge.
- An unrated set of 15 reps is included at the edge; an unrated set of 16 drops.

## Exercise kind

- **The curve's level differs by exercise.** At 70% 1RM the plain 2024 meta-regression puts bench press at 14.08 reps and leg press at 18.96; at 80% bench is 8.82 ([Nuzzo 2024](https://ro.ecu.edu.au/ecuworks2022-2026/3100), [Zourdos review](https://www.strongerbyscience.com/reps-percentage)). That is nearly 5 more reps, about 35% of the bench count.
- **Machines vs free weights:** Smith machine squat 9.6 reps at 70% vs free-weight squat 14; Smith machine bench 7.7 reps at 80% vs free-weight bench 12.2. A fixed equation reads a machine estimate low relative to free weights when the machine lets you do more reps.
- **Leg press breaks most.** Reynolds' leg press data had the larger error (linear SEE 11.0 kg vs bench 2.6 kg), and LeSuer found all equations underestimated the deadlift. One formula cannot be right for every exercise.
- **RPE accuracy does not differ by exercise** (p = 0.688, Remmert 2023); it is somewhat better in upper-body lifts (Russo 2025). So the formula's level is where exercise matters, not the rating.

The app's current single Wathen formula has no per-exercise correction. That is a known, measured source of bias, largest on leg press and squat machines.

## Trained vs novice

- **Training status has minimal effect** on the reps-%1RM curve. Shimano et al. (2006) tested trained and untrained men on the back squat, bench press and arm curl at 60, 80 and 90% 1RM. The number of reps depended on the exercise (more on the more muscle-mass-heavy squat), not on training status, apart from bench at 90% ([Shimano 2006](https://pubmed.ncbi.nlm.nih.gov/17194239/)). Nuzzo 2024 and Grgic 2020 (1RM reliability) agree.
- **Training background, not just training status, does matter.** Richens and Cleather (2014), on the leg press, found endurance-trained runners did 39.9 reps at 70% 1RM and 19.8 at 80%, while weightlifters did 17.9 and 11.8 (as cited in [Qin 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC11934800)). Roughly double the reps for the same percentage. An endurance-background lifter's high-rep sets are further from the formula's assumption.
- Remmert 2023 found no effect of training experience on RIR accuracy (p = 0.462). Novices and experienced lifters rate similar sets similarly well.

## Open uncertainties

- No peer-reviewed study directly measures the e1RM error at 13 to 15 effective reps in real free-weight training logs. The 15 edge rests on the trend in R², the RTS 12-rep limit, rating error that grows with rep count, and Beia's direct 15-rep machine tests, not on one free-weight measurement.
- Prediction equations were built on barbell bench press, squat and deadlift, and on leg press. Machine, cable and isolation exercises are largely unvalidated.
- A 2026 preprint ([Marzagao, arXiv:2603.17495](https://arxiv.org/abs/2603.17495), 303,494 sets from 14,966 app users, 388 exercises) proposes a weight-dependent equation: `e1RM = w * (1 + (r - 1)^0.85 / (-2.55 + 4.58 ln(w)))`. It is not peer-reviewed and was checked only for internal consistency between sets, not against measured maxima. Interesting for the exercise bias, but not ready to adopt.
- RIR ratings in this app are self-entered, often on isolation machines, with no feedback. Real-world reliability may be worse than the lab studies above.
- The app treats unrated sets as taken to failure. If most sets are not, every unrated 1RM reads a few percent high. There is no way to tell from the data which sets were true maxima.

## Sources

- Beia R, Wassermann A, Raps S, Mayhew J, Uder M, Kemmler W (2024). Sports (Basel) 12(9):233. [PMC](https://pmc.ncbi.nlm.nih.gov/articles/PMC11435939/)
- Zourdos MC, Goldsmith JA, Helms ER, Trepeck C, Halle JL, Mendez KM, Cooke DM, Haischer MH, Sousa CA, Klemp A, Byrnes RK (2021). J Strength Cond Res 35(2S):S158-S165. [PubMed](https://pubmed.ncbi.nlm.nih.gov/30747900/), [DOI](https://doi.org/10.1519/JSC.0000000000002995)
- LeSuer DA, McCormick JH, Mayhew JL, Wasserstein RL, Arnold MD (1997). J Strength Cond Res 11(4):211-213. [Scholar](https://scholar.google.com/scholar_lookup?journal=J+Strength+Cond+Res&title=The+accuracy+of+prediction+equations+for+estimating+1-RM+performance+in+the+bench+press%2C+squat%2C+and+deadlift&author=DA+LeSuer&author=JH+McCormick&author=JL+Mayhew&author=RL+Wasserstein&author=MD+Arnold&volume=11&publication_year=1997&pages=211-213)
- Reynolds JM, Gordon TJ, Robergs RA (2006). J Strength Cond Res 20(3):584-592. [PDF](https://www.unm.edu/~rrobergs/478RMStrengthPrediction.pdf), [PubMed](https://pubmed.ncbi.nlm.nih.gov/16937972/)
- Grgic J, Lazinica B, Schoenfeld BJ, Pedisic Z (2020). Sports Med Open 6:31. [PubMed](https://pubmed.ncbi.nlm.nih.gov/32681399/)
- Nuzzo JL, Pinto MD, Nosaka K, Steele J (2024). Sports Med 54:303-321. [ECU](https://ro.ecu.edu.au/ecuworks2022-2026/3100)
- Qin X, Liu B, García-Ramos A (2025). BMC Sports Sci Med Rehabil 17:60. [PMC](https://pmc.ncbi.nlm.nih.gov/articles/PMC11934800)
- Refalo MC, Remmert JF, et al. (2023). J Strength Cond Res. [Abstract](https://www.researchgate.net/publication/375687905_Accuracy_of_Intraset_Repetitions-in-Reserve_Predictions_During_the_Bench_Press_Exercise_in_Resistance-Trained_Male_and_Female_Subjects)
- Remmert JF, Laurson KR, Zourdos MC (2023). Percept Mot Skills. [Sage](https://journals.sagepub.com/doi/10.1177/00315125231169868)
- Russo et al. (2025). Systematic review, RIR scale accuracy. [PDF](https://www.rdpc.uevora.pt/bitstream/10174/39438/1/2025%20Russo%20et%20al.%20Factors%20influencing%20the%20accuracy%20of%20the%20repetition%20in%20reserve%20scale%20in%20resistance%20training%20%20a%20systematic%20review.pdf)
- Shimano T, Kraemer WJ, et al. (2006). J Strength Cond Res 20(4):819-823. [PubMed](https://pubmed.ncbi.nlm.nih.gov/17194239/)
- Richens B, Cleather DJ (2014). Biol Sport 31:157-161. Cited in Qin 2025.
- Zourdos MC (2023). Review of Nuzzo 2024. [Stronger by Science](https://www.strongerbyscience.com/reps-percentage)
- Tuchscherer / RTS RPE chart. [Table](https://bingemind.com/rpe-chart)
- Marzagao T (2026). arXiv:2603.17495. [arXiv](https://arxiv.org/abs/2603.17495)

Original formula publications (not read directly; equations are the standard ones): Epley 1985, Brzycki 1993, Lombardi 1989, O'Conner et al. 1989, Wathen 1994, Lander 1985, Mayhew et al. 1992.
