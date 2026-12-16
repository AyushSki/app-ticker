# NEC Ticker

NEC Ticker is a Windows desktop Pomodoro timer that shows short NEC study cards while you work.

## Run it

Extract the ZIP and keep `Start NEC Ticker.cmd`, `NecTicker.ps1`, and `nec-cards.json` together. Double-click `Start NEC Ticker.cmd`. The launcher opens the app without leaving a Command Prompt window open. The app uses Windows PowerShell 5.1 and Windows Forms.

## Use it

- Select **Start focus** for a 25-minute session. The timer shows the upcoming five-minute break and starts its countdown automatically at the end of focus. After the break, select **Start focus** when you're ready. Select **End break** if you want to return to the focus timer early.
- An NEC card appears at the start of each break. Use **Show cards** to also see cards every 10 or 15 minutes of focus time, or choose **Only when I ask** for quiet sessions. Automatic cards close after 45 seconds unless your pointer is over the card. Cards you open yourself stay visible until you dismiss them.
- Select **Show NEC card** to study whenever you want. **Next card** draws from the shuffled deck, and **Open source** opens the supporting reference.
- Use **Save** on any card and **Saved cards** to review your collection. Select **Unsave** to remove a card from that collection.
- Drag the window to your preferred corner. Clear **Keep on top** to let other windows cover it. The app remembers your position, notification preferences, saved cards, and the number of focus sessions completed today. The countdown starts fresh when you reopen it.

The app stores its settings on this Windows account under `%LOCALAPPDATA%\NEC Ticker`.

The app includes 40 [2023 NEC](https://www.nfpa.org/product/nfpa-70-national-electrical-code-nec/p0070code?edition=2023&format=PDF) study cards. Topics include load calculations, protection, grounding, raceways, fault ratings, HVAC, elevators, EV charging, and emergency and standby power. Each shuffle works through the full deck during the current app session. For project decisions, verify the requirements in the edition adopted for the project and any local amendments.
