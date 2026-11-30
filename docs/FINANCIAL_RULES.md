# Financial rules

- Amounts use integer minor units (paise for INR); no floating-point currency math.
- Every posted event has equal total debits and credits.
- Income: debit a financial asset account, credit income.
- Expense: debit expense category, credit cash/bank/wallet or credit-card liability.
- Transfer: debit the destination account and credit the source account. It is excluded from income and spending.
- Credit-card purchase records the expense once and increases the card liability. Card repayment is a transfer that reduces the liability; it is not another expense.
- Investment purchase is a transfer from cash/bank to an investment asset.
- Income minus expenses is savings. Investment purchases and transfers do not change it.
- Net worth is assets less liabilities.
- UTC timestamps are persisted; month boundaries and display use the device's local timezone (configured for Asia/Kolkata in V1).
- Posted records should be reversed with an auditable compensating entry; silent mutation is not acceptable.

The current app implements integer INR amounts, balanced manual income/expense entries, and balanced transfers. Historical reversal, investment trades, and additional currencies remain to be implemented.
