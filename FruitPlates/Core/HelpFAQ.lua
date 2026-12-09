local FP = _G.FruitPlates

FP.HelpFAQ = {
    {title = "Client Limitations", questions = {
        {
            question = "Why don't I see castbars on every nameplate?",
            answer = "The 3.3.5a client requires a valid unit token (target, mouseover, arena1-5) to retrieve accurate cast information. The combat log does not provide actual cast durations or reliably report all cast cancellations. FruitPlates deliberately avoids displaying guessed castbars.",
        },
        {
            question = "Why are some buffs and debuffs missing outside arena?",
            answer = "Unlike modern WoW clients, 3.3.5a does not provide direct access to unit information through nameplates. Without a reliable unit token, we cannot retrieve active auras and their remaining durations. This is particularly problematic with NPCs sharing identical names, which is why NPC aura tracking is restricted to your current target. In arena, dedicated unit tokens overcome this limitation.",
        },
        {
            question = "Are absorption values accurate?",
            answer = "Absorption values are estimates. The 3.3.5a client does not expose exact remaining absorption amounts. FruitPlates uses researched spell coefficients, talent and glyph modifiers, representative PvP gear statistics and combat-log tracking to estimate them.",
        },
        {
            question = "Are totem tick timers accurate? Why are they arena-exclusive?",
            answer = "Totem timers are predictions based on known spell mechanics, not actual server-side countdowns. The feature is currently restricted to arenas to maintain reliable tracking.",
        },
    }},
    {title = "Aura Management", questions = {
        {
            question = "How do I customize which auras are displayed?",
            answer = "Open /fp, navigate to Enemy Buffs&Debuffs or Friendly Buffs&Debuffs and click an aura group in the Current Layout preview. The Aura Manager allows you to add, remove, prioritize and customize spells individually.",
        },
        {
            question = "How do I change the position and appearance of auras?",
            answer = "Open the desired aura group in the Aura Manager and switch to the Layout tab. Each group has independent positioning, icon size, spacing and growth direction settings.",
        },
        {
            question = "What is the difference between removing and blacklisting an aura?",
            answer = "Removing an aura deletes its assigned rule. It may still appear in the Bottom group through automatic personal aura tracking. Blacklisting an aura prevents it from being displayed entirely within the corresponding enemy or friendly aura system.",
        },
        {
            question = "Why are some friendly buffs and debuffs not displayed?",
            answer = "Friendly aura tracking uses an independent whitelist. Only spells included in the Friendly Aura Manager are eligible to be displayed.",
        },
        {
            question = "Why are multiple spell IDs grouped together?",
            answer = "Different ranks and variations of the same spell are grouped together for easier management. You can still search for a specific spell ID to customize individual ranks.",
        },
        {
            question = "What do aura priorities do?",
            answer = "Priorities determine which auras take precedence within their assigned group. Higher-priority auras are displayed before lower-priority ones, allowing important effects to remain visible when multiple auras are active.",
        },
    }},
    {title = "Installation & Troubleshooting", questions = {
        {
            question = "Does FruitPlates require awesomeWotLK or any other dependencies?",
            answer = "No. FruitPlates is a completely standalone addon designed for the original 3.3.5a client. No additional addons, client modifications or external dependencies are required.",
        },
        {
            question = "Can I use FruitPlates alongside other nameplate addons?",
            answer = "It is not recommended to run multiple addons that modify nameplates simultaneously. They may interfere with each other, resulting in visual inconsistencies or unexpected behavior.",
        },
        {
            question = "How do I update FruitPlates without losing my settings?",
            answer = "Download the latest release from GitHub and replace the existing FruitPlates folder in Interface/AddOns. Your settings are stored separately in SavedVariables and will be preserved.",
        },
        {
            question = "How do I restore the default settings?",
            answer = "Open /fp, navigate to the Profile category and select Reset Current Profile. This restores all factory settings, including aura assignments, blacklists and layout configurations.",
        },
        {
            question = "Does FruitPlates affect game performance?",
            answer = "FruitPlates is designed with performance in mind, using lightweight event-driven logic, reusable UI elements and controlled update intervals. However, actual performance may vary depending on your hardware, settings, other installed addons and the number of visible nameplates.",
        },
        {
            question = "How do I report a bug or suggest a feature?",
            answer = "Make sure you are running the latest available version. When reporting a bug, include a description of the issue, steps to reproduce it and any relevant screenshots or Lua errors. You can contact the developer through Discord or GitHub.",
        },
    }},
}
