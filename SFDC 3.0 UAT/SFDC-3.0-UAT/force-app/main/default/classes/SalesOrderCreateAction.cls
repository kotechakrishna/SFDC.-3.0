public with sharing class SalesOrderCreateAction implements TriggerAction.AfterUpdate {

    public void afterUpdate(List<SObject> newList, List<SObject> oldList) {
        if (PartnerFunctionSyncService.runningAsIntegrationUser()) {
            return;
        }

        Map<Id, Order__c> oldMap = new Map<Id, Order__c>((List<Order__c>) oldList);
        Set<Id> qualifyingIds = new Set<Id>();

        for (SObject sObj : newList) {
            Order__c ord = (Order__c) sObj;
            Order__c oldOrd = oldMap.get(ord.Id);

            if (String.isBlank(ord.SO_Reference_Id__c) || ord.Status__c == 'Open') {
                continue;
            }

            Boolean soRefJustFilled = String.isBlank(oldOrd.SO_Reference_Id__c)
                && String.isNotBlank(ord.SO_Reference_Id__c);
            Boolean statusLeftOpen = oldOrd.Status__c == 'Open'
                && ord.Status__c != 'Open';

            if (soRefJustFilled || statusLeftOpen) {
                qualifyingIds.add(ord.Id);
            }
        }

        if (qualifyingIds.isEmpty()) {
            return;
        }

        // Same field list the Sales Order fill uses, so every mapped Order field is queried.
        List<Order__c> orders = Database.query('SELECT ' + SalesOrderHandler.orderFieldsForQuery()
            + ' FROM Order__c WHERE Id IN :qualifyingIds');

        SalesOrderHandler.createFromOrders(orders);
    }
}