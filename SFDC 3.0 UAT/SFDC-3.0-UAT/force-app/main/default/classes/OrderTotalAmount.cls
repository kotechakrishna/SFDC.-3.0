/**
 * @description : Trigger Action on Order__c (before update). Keeps Total Order Amount equal to the Order Amount roll-up
 *                (sum of the Order line Amounts): filled when blank, and refreshed whenever the line total changes.
 *                Adding, editing or deleting an Order line recalculates the roll-up, which re-saves the Order.
 */
public with sharing class OrderTotalAmount implements TriggerAction.BeforeUpdate {

    public void beforeUpdate(List<SObject> newList, List<SObject> oldList) {
        Map<Id, Order__c> oldMap = new Map<Id, Order__c>((List<Order__c>) oldList);
        for (Order__c ord : (List<Order__c>) newList) {
            if (ord.Order_Amount__c != null
                    && (ord.Total_Order_Amount__c == null || ord.Order_Amount__c != oldMap.get(ord.Id).Order_Amount__c)) {
                ord.Total_Order_Amount__c = ord.Order_Amount__c;
            }
        }
    }
}