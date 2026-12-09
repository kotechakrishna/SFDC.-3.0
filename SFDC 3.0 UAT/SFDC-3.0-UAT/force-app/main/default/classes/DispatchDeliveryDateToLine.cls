/**
 * @description : Trigger Action on Dispatch__c (after insert, after update). Copies the Dispatch Delivery Date to its
 *                Sales Order line: the Dispatch's SO line link, else its Sales Order's only line (SAP links Dispatch
 *                to the Sales Order header only). Failures are logged, never block the Dispatch save.
 */
public with sharing class DispatchDeliveryDateToLine implements TriggerAction.AfterInsert, TriggerAction.AfterUpdate {

    public void afterInsert(List<SObject> newList) {
        copyDates((List<Dispatch__c>) newList);
    }

    public void afterUpdate(List<SObject> newList, List<SObject> oldList) {
        copyDates((List<Dispatch__c>) newList);
    }

    private static void copyDates(List<Dispatch__c> dispatches) {
        Set<Id> soIds = new Set<Id>();
        for (Dispatch__c d : dispatches) {
            if (d.Delivery_Date_PGI__c != null && d.SalesOrder_Line_Item__c == null && d.SalesOrder__c != null) {
                soIds.add(d.SalesOrder__c);
            }
        }
        Map<Id, Id> onlyLineBySoId = new Map<Id, Id>();
        Set<Id> multiLineSoIds = new Set<Id>();
        if (!soIds.isEmpty()) {
            for (SalesOrder_Line_Item__c line : [SELECT Id, SalesOrder__c FROM SalesOrder_Line_Item__c
                                                 WHERE SalesOrder__c IN :soIds WITH SYSTEM_MODE]) {
                if (onlyLineBySoId.containsKey(line.SalesOrder__c)) {
                    multiLineSoIds.add(line.SalesOrder__c);
                }
                onlyLineBySoId.put(line.SalesOrder__c, line.Id);
            }
            for (Id soId : multiLineSoIds) {
                onlyLineBySoId.remove(soId);
            }
        }

        // Several Dispatches for one line in the same save: the latest Delivery Date wins.
        Map<Id, SalesOrder_Line_Item__c> updates = new Map<Id, SalesOrder_Line_Item__c>();
        for (Dispatch__c d : dispatches) {
            Id lineId = d.SalesOrder_Line_Item__c != null ? d.SalesOrder_Line_Item__c : onlyLineBySoId.get(d.SalesOrder__c);
            if (d.Delivery_Date_PGI__c == null || lineId == null) {
                continue;
            }
            SalesOrder_Line_Item__c line = updates.get(lineId);
            if (line == null || line.Delivery_Date__c < d.Delivery_Date_PGI__c) {
                updates.put(lineId, new SalesOrder_Line_Item__c(Id = lineId, Delivery_Date__c = d.Delivery_Date_PGI__c));
            }
        }
        if (updates.isEmpty()) {
            return;
        }

        List<SalesOrder_Line_Item__c> lines = updates.values();
        List<Database.SaveResult> results = Database.update(lines, false, AccessLevel.SYSTEM_MODE);
        List<Error_Log__c> logs = new List<Error_Log__c>();
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                logs.add(ExceptionLogger.logError('DispatchDeliveryDateToLine', 'copyDates', 'SalesOrderLineDeliveryDateError',
                    String.valueOf(lines[i].Id), String.valueOf(results[i].getErrors()[0].getMessage()).left(255), true));
            }
        }
        if (!logs.isEmpty()) {
            try {
                ExceptionLogger.logErrorList(logs);
            } catch (Exception ignore) {
                // logging must never fail the Dispatch save
            }
        }
    }
}