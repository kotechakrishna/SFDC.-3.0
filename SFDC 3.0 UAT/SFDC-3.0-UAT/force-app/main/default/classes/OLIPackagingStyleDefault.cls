public without sharing class OLIPackagingStyleDefault implements TriggerAction.BeforeInsert {
    public void beforeInsert(List<OpportunityLineItem> newList) {
        Set<Id> productIds = new Set<Id>();
        for (OpportunityLineItem oli : newList) {
            if (oli.Product2Id != null) {
                productIds.add(oli.Product2Id);
            }
        }
        if (productIds.isEmpty()) {
            return;
        }
        Map<Id, Product2> products = new Map<Id, Product2>(
            [SELECT Id, Packaging_Style__c FROM Product2 WHERE Id IN :productIds]
        );
        for (OpportunityLineItem oli : newList) {
            if (oli.Product2Id != null && products.containsKey(oli.Product2Id)) {
                String style = products.get(oli.Product2Id).Packaging_Style__c;
                if (String.isNotBlank(style)) {
                    oli.Packaging_Style__c = style;
                }
            }
        }
    }
}