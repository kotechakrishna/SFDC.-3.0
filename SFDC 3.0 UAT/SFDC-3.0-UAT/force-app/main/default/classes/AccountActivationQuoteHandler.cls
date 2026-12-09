public class AccountActivationQuoteHandler implements TriggerAction.AfterUpdate {

    public void afterUpdate(List<Account> newList, List<Account> oldList) {
        Map<Id, Account> oldMap = new Map<Id, Account>(oldList);
        Set<Id> activatedIds = new Set<Id>();
        for (Account a : newList) {
            if (a.Accout_Status__c == 'Active' && oldMap.get(a.Id).Accout_Status__c != 'Active') {
                activatedIds.add(a.Id);
            }
        }
        if (activatedIds.isEmpty()) return;

        List<Quote> quotes = [
            SELECT Id, OpportunityId, Ship_To_Party__c, Bill_To_Party__c, Opportunity.AccountId, CreatedDate
            FROM Quote
            WHERE Opportunity.AccountId IN :activatedIds
            AND Status = 'Customer Accepted'
            ORDER BY CreatedDate DESC
        ];

        Set<Id> seenOpps = new Set<Id>();
        List<Quote> toUpdate = new List<Quote>();
        for (Quote q : quotes) {
            if (seenOpps.contains(q.OpportunityId)) continue;
            seenOpps.add(q.OpportunityId);

            Id accountId = q.Opportunity.AccountId;
            Boolean needsUpdate = false;
            if (q.Ship_To_Party__c == null) {
                q.Ship_To_Party__c = accountId;
                needsUpdate = true;
            }
            if (q.Bill_To_Party__c == null) {
                q.Bill_To_Party__c = accountId;
                needsUpdate = true;
            }
            if (needsUpdate) toUpdate.add(q);
        }

        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }
}