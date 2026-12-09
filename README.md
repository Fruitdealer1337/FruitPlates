# FruitPlates

**Standalone nameplate addon for World of Warcraft 3.3.5a / WotLK.**

Built primarily for arena and PvP, with a focus on clean visuals, reliable information, customization and lightweight performance.

No awesomeWotLK or external dependencies required.

[Download FruitPlates](https://github.com/Fruitdealer1337/FruitPlates/releases/latest)

<img src="gif-media/arenashowcase1.gif" alt="FruitPlates nameplates in live arena" width="320">   <img src="gif-media/arenshowcase2.gif" alt="FruitPlates nameplates in live arena2" width="320">

---

## Nameplates

Customize enemy players, friendly players, NPCs and pets independently.

Choose between Classic, Rounded and Rounded with Shadow styles, alongside various healthbar textures, class icons, health text formats and target highlights.

<img src="gif-media/rounded.png" alt="FruitPlates Rounded" width="300">   <img src="gif-media/classic.png" alt="FruitPlates Classic" width="300">

## Buffs & Debuffs

FruitPlates comes with over 300 preconfigured spell IDs and a fully customizable in-game Aura Manager.

- Four independent enemy aura groups
- Dedicated friendly Aura Manager
- Spell search by name or ID, including multiple ranks
- Custom priorities, outlines and glows
- Independent blacklists and layout settings

No more editing Lua files. Simply click an aura group in the configuration preview to customize it.

<img src="gif-media/aura_managed.png" alt="FruitPlates Aura Manager" width="750">

## Castbars

Track enemy arena castbars without targeting the enemy, including interrupted casts, canceled casts and uninterruptible spells.


<table>
  <tr>
    <td align="center"><strong>Interrupted</strong></td>
    <td align="center"><strong>Do Not Kick</strong></td>
    <td align="center"><strong>Canceled</strong></td>
  </tr>
  <tr>
    <td><img src="gif-media/interrupt.gif" alt="Interrupted castbar" width="200"></td>
    <td><img src="gif-media/donotkick.gif" alt="Do not kick castbar" width="200"></td>
    <td><img src="gif-media/canceled.gif" alt="Canceled castbar" width="200"></td>
  </tr>
</table>


## Totems

Display selected totems as customizable icons or traditional nameplates.

In arenas, supported totems can also display predicted tick timers through animated swipes, decimal countdowns and pulse effects.

Know when the next Tremor, Cleansing or Earthbind tick is expected.

<img src="gif-media/totem_animation.gif" alt="FruitPlates Totems" width="150">

## Absorption

FruitPlates brings a modern-style absorption overlay to the 3.3.5a client.

Since WotLK does not expose exact remaining absorption values, FruitPlates estimates them using spell coefficients, talent and glyph modifiers, and spell power data collected from Warmane's Season 8 arena ladder.

The initial research covered 166 characters, with 120 profiles.

Shield applications, absorbed damage and overlapping effects are then tracked through the combat log to estimate remaining absorption in real time.

The values are estimates, not exact server-side amounts. No live Armory requests or external dependencies are required.

<img src="gif-media/absorption.gif" alt="FruitPlates absorption" width="300">

## Configuration

Every major visual feature can be customized directly in-game.

The resizable configuration window includes live nameplate previews, interactive aura groups and animated totem previews, allowing you to see your changes without entering combat.

Open the configuration with `/fp`.

<img src="gif-media/gui.gif" alt="FruitPlates configuration GUI" width="750">


---

## Installation

1. Download the latest release.
2. Extract FruitPlates into `Interface/AddOns/`.
3. Restart the game or reload your UI.
4. Type `/fp` to open the configuration.

**Updating?** Replace the old addon folder and keep your SavedVariables.

## Compatibility

Designed for WoW 3.3.5a, primarily Warmane.

FruitPlates also supports battlegrounds, duels and open-world gameplay, although some tracking features are arena-exclusive due to the limitations of the original client.

When a unit cannot be reliably identified, FruitPlates prefers missing information over incorrect information.

## Special thanks

**Asuri**  for his enormous support throughout the project, providing textures, class icons, ideas, testing and the inspiration behind several features.

And everyone who has been testing FruitPlates throughout its beta.

---

# FAQ

## Client Limitations

<details>
<summary><strong>Why don&#x27;t I see castbars on every nameplate?</strong></summary>

The 3.3.5a client requires a valid unit token (target, mouseover, arena1–5) to retrieve accurate cast information. The combat log does not provide actual cast durations or reliably report all cast cancellations. FruitPlates deliberately avoids displaying guessed castbars.

</details>

<details>
<summary><strong>Why are some buffs and debuffs missing outside arena?</strong></summary>

Unlike modern WoW clients, 3.3.5a does not provide direct access to unit information through nameplates. Without a reliable unit token, we cannot retrieve active auras and their remaining durations. This is particularly problematic with NPCs sharing identical names, which is why NPC aura tracking is restricted to your current target. In arena, dedicated unit tokens overcome this limitation.

</details>

<details>
<summary><strong>Are absorption values accurate?</strong></summary>

Absorption values are estimates. The 3.3.5a client does not expose exact remaining absorption amounts. FruitPlates uses researched spell coefficients, talent and glyph modifiers, representative PvP gear statistics and combat-log tracking to estimate them.

</details>

<details>
<summary><strong>Are totem tick timers accurate? Why are they arena-exclusive?</strong></summary>

Totem timers are predictions based on known spell mechanics, not actual server-side countdowns. The feature is currently restricted to arenas to maintain reliable tracking.

</details>

## Aura Management

<details>
<summary><strong>How do I customize which auras are displayed?</strong></summary>

Open `/fp`, navigate to Enemy Buffs&Debuffs or Friendly Buffs&Debuffs and click an aura group in the Current Layout preview. The Aura Manager allows you to add, remove, prioritize and customize spells individually.

</details>

<details>
<summary><strong>How do I change the position and appearance of auras?</strong></summary>

Open the desired aura group in the Aura Manager and switch to the Layout tab. Each group has independent positioning, icon size, spacing and growth direction settings.

</details>

<details>
<summary><strong>What is the difference between removing and blacklisting an aura?</strong></summary>

Removing an aura deletes its assigned rule. It may still appear in the Bottom group through automatic personal aura tracking. Blacklisting an aura prevents it from being displayed entirely within the corresponding enemy or friendly aura system.

</details>

<details>
<summary><strong>Why are some friendly buffs and debuffs not displayed?</strong></summary>

Friendly aura tracking uses an independent whitelist. Only spells included in the Friendly Aura Manager are eligible to be displayed.

</details>

<details>
<summary><strong>Why are multiple spell IDs grouped together?</strong></summary>

Different ranks and variations of the same spell are grouped together for easier management. You can still search for a specific spell ID to customize individual ranks.

</details>

<details>
<summary><strong>What do aura priorities do?</strong></summary>

Priorities determine which auras take precedence within their assigned group. Higher-priority auras are displayed before lower-priority ones, allowing important effects to remain visible when multiple auras are active.

</details>

## Installation & Troubleshooting

<details>
<summary><strong>Does FruitPlates require awesomeWotLK or any other dependencies?</strong></summary>

No. FruitPlates is a completely standalone addon designed for the original 3.3.5a client. No additional addons, client modifications or external dependencies are required.

</details>

<details>
<summary><strong>Can I use FruitPlates alongside other nameplate addons?</strong></summary>

It is not recommended to run multiple addons that modify nameplates simultaneously. They may interfere with each other, resulting in visual inconsistencies or unexpected behavior.

</details>

<details>
<summary><strong>How do I update FruitPlates without losing my settings?</strong></summary>

Download the latest release from GitHub and replace the existing FruitPlates folder in `Interface/AddOns`. Your settings are stored separately in SavedVariables and will be preserved.

</details>

<details>
<summary><strong>How do I restore the default settings?</strong></summary>

Open `/fp`, navigate to the Profile category and select Reset Current Profile. This restores all factory settings, including aura assignments, blacklists and layout configurations.

</details>

<details>
<summary><strong>Does FruitPlates affect game performance?</strong></summary>

FruitPlates is designed with performance in mind, using lightweight event-driven logic, reusable UI elements and controlled update intervals. However, actual performance may vary depending on your hardware, settings, other installed addons and the number of visible nameplates.

</details>

<details>
<summary><strong>How do I report a bug or suggest a feature?</strong></summary>

Make sure you are running the latest available version. When reporting a bug, include a description of the issue, steps to reproduce it and any relevant screenshots or Lua errors. You can contact the developer through Discord or GitHub.

</details>
