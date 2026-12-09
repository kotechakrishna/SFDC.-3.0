/**
 * @description : Trigger Action on Order__c (before insert, before update), see SalesOrderPartnerService:
 *                corrects parties on orders created from an Opportunity, copies Ship-To / Bill-To addresses (typed addresses are rejected),
 *                fills the Bill To / Ship To address text in the Account page order (AccountAddressText), and
 *                checks Ship-To / Bill-To are the Sold-To or a synced SH / BP partner of the Sold-To's Sales Area.
 */
public with sharing class SalesOrderPartnerValidation implements TriggerAction.BeforeInsert, TriggerAction.BeforeUpdate {

    private static final Map<String, String> PARTY_BY_ADDRESS_FIELD = new Map<String, String>{
        'Bill_To_Address__c' => 'Bill_to_Party__c',
        'Ship_To_Address__c' => 'Ship_to_Party__c'
    };

    public void beforeInsert(List<SObject> newList) {
        SalesOrderPartnerService.applyOpportunityDefaults((List<Order__c>) newList);
        SalesOrderPartnerService.copyAddresses((List<Order__c>) newList, null);
        AccountAddressText.fill(newList, PARTY_BY_ADDRESS_FIELD, null, '\n');
        SalesOrderPartnerService.blockTypedAddresses((List<Order__c>) newList, null);
        SalesOrderPartnerService.validate((List<Order__c>) newList, null);
    }

    public void beforeUpdate(List<SObject> newList, List<SObject> oldList) {
        Map<Id, Order__c> oldMap = new Map<Id, Order__c>((List<Order__c>) oldList);
        SalesOrderPartnerService.copyAddresses((List<Order__c>) newList, oldMap);
        AccountAddressText.fill(newList, PARTY_BY_ADDRESS_FIELD, null, '\n');
        SalesOrderPartnerService.blockTypedAddresses((List<Order__c>) newList, oldMap);
        SalesOrderPartnerService.validate((List<Order__c>) newList, oldMap);
    }
}