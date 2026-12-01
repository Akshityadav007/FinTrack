# Future plans

## Splitwise-style shared expenses

Add an optional expense-sharing feature so users can track group expenses and see who owes whom, alongside the existing personal ledger.

### Planned capabilities

- Create and manage groups for trips, households, or other shared costs.
- Add an expense with a payer, date, description, and participants.
- Split an expense equally or enter custom amounts/shares for each participant.
- Show each participant's net balance and suggest settlements that reduce the number of repayments.
- Record repayments and keep an understandable history of expenses and settlements.
- Let the user choose whether a shared expense also appears in their personal ledger, avoiding accidental double counting.

### Design notes

- Keep this feature optional; it should not change existing personal expense, budget, or account behavior.
- Start with clear local data and manual participant/repayment entry. Decide on account sign-in, sharing, synchronization, and invitations before implementing multi-device groups.
- Keep group balances separate from financial-account balances. A recorded settlement should not move real money automatically.
- Validate that each split adds up to the expense total, and handle rounding, partial repayments, editing, and deleting through auditable changes.
- Define data export, backup, and privacy behavior before storing other people's names or shared financial details.

### Status

Planned; no Splitwise integration or shared-group workflow is implemented yet.
