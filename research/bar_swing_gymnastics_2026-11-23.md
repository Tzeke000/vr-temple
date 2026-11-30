# Bar swinging + monkey bars — gymnastics physics → LUMEN model (swing9-1123, list: DK-9-T)

Zeke VR 11-22 22:11–22:29 and 11-23 11:0x: when you grab a bar it must stay in your hand. A joystick drives the swing and builds real momentum. Letting go flies you to the next bar. Monkey bars: grab, and throw yourself from one to the next. Distance comes from **momentum plus body weight, not the strength stat**. This is Zeke's own design. BONELAB has no bar swinging.

## What the literature says (numbers + sources)
- **Pumping (variable-length pendulum).** Gymnasts lengthen and shorten the body at the right phases: flex (CoM in) near the bottom, extend near the top. This is Bauer's 1983 model and the measured behaviour in elite backward giants. https://pubmed.ncbi.nlm.nih.gov/19193466/ · kiiking (the Estonian swing sport): https://arxiv.org/pdf/2308.06818
- **Body-shape change.** Loughborough's high-bar notes say gymnasts stretch about **0.15 m** in a giant circle. A 0.10 m CoM flex adds about 269 J in their idealised example. https://www.lboro.ac.uk/microsites/ssehs/biomechanics/research-biomech/papers/hibarmech00.pdf
- **Bar force.** Measured giant swings put **3.5–3.7 BW** on the bar (Kopp & Reid 1980); Cureton estimated 4.9 BW at 135°. https://ojs.ub.uni-konstanz.de/cpa/article/view/1477/1321 · Uneven-bars giants average **3.1 BW**: https://d.lib.msu.edu/etd/22762/FULL_TEXT/download · One elite reached 5.1–6.6 g: https://media.isbweb.org/images/conf/2009/data/pdf/374.pdf
- **Release velocities.** Tkatchev CoM moves **2.0 m/s horizontal and 3.1–3.4 m/s vertical**, with about 0.75 s of flight. https://core.ac.uk/download/288386222.pdf · https://eprints.kingston.ac.uk/id/eprint/35114/1/Manning-M-35114-AAM.pdf · Uneven-bars CoM speed at the bottom is **4.4–4.9 m/s**. Elite release windows are only **53–63 ms**.
- **Monkey bars (humans).** Bars 0.135 m apart, 0.60 m/s, a period of 1.23 s against a pendulum-predicted 2.21 s, and 30 % energy recovery. Humans showed no flight phase. https://pmc.ncbi.nlm.nih.gov/articles/PMC10177241/ · Gibbons recover 40–80 % of energy. Playground rungs sit 23–38 cm apart.
- **Comfort.** Narrowing the field of view during motion cut sickness, and most players didn't notice it (Fernandes & Feiner 2016). Motion the player drives physically is more comfortable (Meta). Gorilla Tag's arm flings are the existence proof.
- **No source found** for per-swing damping on a bar, for degrees gained per pump, or for gibbon flight distance. Those values below are tagged [inferred].

## The model (scripts/bar_swing.gd + movement_climb_phys.gd `_swing_tick`)
| quantity | value | why |
|---|---|---|
| eye radius at a straight-arm hang | 0.50 m (ClimbPhys ARM_LEN 0.72 − SHOULDER_DOWN 0.22) | the head hangs between the arms |
| pendulum length L | r + 0.70 = **1.20 m** ⇒ period **2.20 s** | a stretched adult's CoM sits 1.0–1.2 m under the bar (physical pendulum) |
| pump per half-swing | ΔE = 3·m·g·Δr·(1 − cos θ₀) + a kick; Δr = **0.15 m** | point-mass pumping derivation, with the gymnast's stretch as Δr; the kick (0.03·g/L) gets a dead hang moving |
| damping | 0.048/s on ω ≈ **10 % energy per cycle** | [inferred]; one pump beats one cycle's loss |
| grip limit | m·g·(3 − 2cos θ₀) ≤ **3.0 BW** (80 kg, two hands) × (80/M)^⅓; one hand × 0.7 | measured 3.1–3.7 BW for gymnasts; muscle/grip per kg ∝ M^-⅓ |
| max swing | 80 kg: **90°** (one hand 63°) · 55 kg: 101° · 120 kg: 79° | from the grip limit; the pump fades over the last 8° |
| release | the **CoM** velocity ω·(r + 0.60) + radial | momentum is distance; the eye's own arc is about half of that |
| catch window | 1.2 s after a release, a held grip catches a bar within **12 cm** of the palm | elite windows of 53–63 ms are too tight for VR |
| comfort | with no input, the core damps any swing energy the player didn't put in (pump, run-up ≥ 0.5 m/s, arm work); the existing XR Tools vignette narrows the view while the body moves | no motion I didn't make |

Mass enters only through the per-kg muscle and grip term. A heavier body pumps slower, tops out lower, and so flies shorter. The pendulum's timing doesn't depend on mass, which is correct physics. Measured: in 5 s of pumping, 55 kg reaches 49° and 120 kg reaches 37°.

## Re-run
`godot --headless --path <project> -s <harness>/unit/barswing9_unit.gd` (BS9_TRACE=1 prints the swing trace)
