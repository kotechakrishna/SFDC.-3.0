// Pre-sync check for the Order__c "Sync Order" action: Order vs synced Quote
// Sold To / Bill To / Ship To must be filled, Active, have an SAP code (AccountNumber) and match.
public with sharing class OrderSyncPrecheck {

    private static final List<String> ROLES = new List<String>{ 'Sold To', 'Bill To', 'Ship To' };

    public class Party {
        @AuraEnabled public String role;
        @AuraEnabled public Id accountId;
        @AuraEnabled public String name;
        @AuraEnabled public String sapCode;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean valid;
        @AuraEnabled public String issue; // short "what to fix" hint shown under the row
    }

    public class Result {
        @AuraEnabled public String orderName;
        @AuraEnabled public String quoteName;
        @AuraEnabled public List<Party> orderParties = new List<Party>();
        @AuraEnabled public List<Party> quoteParties = new List<Party>();
        @AuraEnabled public List<String> errors = new List<String>();
        @AuraEnabled public Boolean ok;
    }

    @AuraEnabled
    public static Result check(Id orderId) {
        Order__c ord = [
            SELECT Name, Sold_to_Party__c, Bill_to_Party__c, Ship_to_Party__c, Opportunity__r.SyncedQuoteId
            FROM Order__c WHERE Id = :orderId WITH USER_MODE LIMIT 1
        ];
        List<Id> orderIds = new List<Id>{ ord.Sold_to_Party__c, ord.Bill_to_Party__c, ord.Ship_to_Party__c };
        List<Id> quoteIds = new List<Id>{ null, null, null };

        Result r = new Result();
        r.orderName = ord.Name;
        if (ord.Opportunity__r?.SyncedQuoteId == null) {
            r.errors.add('No synced Quote found on the Order\'s Opportunity.');
        } else {
            Quote q = [
                SELECT Name, AccountId, Bill_To_Party__c, Ship_To_Party__c
                FROM Quote WHERE Id = :ord.Opportunity__r.SyncedQuoteId WITH USER_MODE LIMIT 1
            ];
            r.quoteName = q.Name;
            quoteIds = new List<Id>{ q.AccountId, q.Bill_To_Party__c, q.Ship_To_Party__c };
        }

        Set<Id> all = new Set<Id>(orderIds);
        all.addAll(quoteIds);
        Map<Id, Account> accs = new Map<Id, Account>([
            SELECT Name, AccountNumber, Accout_Status__c FROM Account WHERE Id IN :all WITH USER_MODE
        ]);

        for (Integer i = 0; i < ROLES.size(); i++) {
            r.orderParties.add(toParty('Order', ROLES[i], accs.get(orderIds[i]), r.errors));
            r.quoteParties.add(toParty('Quote', ROLES[i], accs.get(quoteIds[i]), r.errors));
            if (orderIds[i] != null && quoteIds[i] != null && orderIds[i] != quoteIds[i]) {
                r.errors.add(ROLES[i] + ' is different on the Order and the Quote - make them the same account.');
                for (Party p : new List<Party>{ r.orderParties[i], r.quoteParties[i] }) {
                    p.valid = false;
                    p.issue = p.issue == null ? 'Does not match the other record' : p.issue;
                }
            }
        }
        r.ok = r.errors.isEmpty();
        return r;
    }

    private static Party toParty(String src, String role, Account a, List<String> errors) {
        Party p = new Party();
        p.role = role;
        p.valid = true;
        if (a == null) {
            p.issue = 'Not selected - choose a ' + role + ' account on the ' + src;
            errors.add(src + ': ' + role + ' account is not selected.');
            p.valid = false;
            return p;
        }
        p.accountId = a.Id;
        p.name = a.Name;
        p.sapCode = a.AccountNumber;
        p.status = a.Accout_Status__c;
        if (String.isBlank(a.AccountNumber) || a.Accout_Status__c != 'Active') {
            p.issue = 'Not activated in SAP - activate this account first';
            errors.add('Activate account "' + a.Name + '" (' + src + ' ' + role + ') - it is '
                + (String.isBlank(a.AccountNumber) ? 'missing an SAP code' : 'not Active') + '.');
            p.valid = false;
        }
        return p;
    }
}