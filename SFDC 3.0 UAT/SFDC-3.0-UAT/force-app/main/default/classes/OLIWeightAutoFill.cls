public without sharing class OLIWeightAutoFill implements TriggerAction.BeforeInsert {

    public void beforeInsert(List<SObject> newList) {
        Set<Id> productIds = new Set<Id>();
        for (OpportunityLineItem oli : (List<OpportunityLineItem>) newList) {
            if (oli.Product2Id != null) {
                productIds.add(oli.Product2Id);
            }
        }
        if (productIds.isEmpty()) {
            return;
        }

        Map<Id, Product2> products = new Map<Id, Product2>([
            SELECT Id, Weight__c FROM Product2 WHERE Id IN :productIds
        ]);

        for (OpportunityLineItem oli : (List<OpportunityLineItem>) newList) {
            Product2 p = products.get(oli.Product2Id);
            if (p == null) {
                continue;
            }
            if (oli.Weight__c == null && p.Weight__c != null) {
                oli.Weight__c = p.Weight__c;
            }
        }
    }
}