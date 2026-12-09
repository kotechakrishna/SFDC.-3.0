/**
 * @description : Trigger Action on Quote (before insert, before update). Fills the hidden Bill To / Ship To address
 *                text from the Bill-To / Ship-To Party account (Quote Account when blank), in the Account page order
 *                with region and country names. The Bill To / Ship To formulas (Account_Address__c,
 *                Account_Ship_to_Address__c) show this text with '|' turned into line breaks.
 *                Update_Related_Quote_of_the_Account touches open quotes when the account address changes.
 */
public with sharing class QuoteAddressFill implements TriggerAction.BeforeInsert, TriggerAction.BeforeUpdate {

    @TestVisible
    private static final String LINE_SEPARATOR = '|';

    private static final Map<String, String> PARTY_BY_ADDRESS_FIELD = new Map<String, String>{
        'Bill_To_Address_Text__c' => 'Bill_To_Party__c',
        'Ship_To_Address_Text__c' => 'Ship_To_Party__c'
    };

    public void beforeInsert(List<SObject> newList) {
        AccountAddressText.fill(newList, PARTY_BY_ADDRESS_FIELD, 'AccountId', LINE_SEPARATOR);
    }

    public void beforeUpdate(List<SObject> newList, List<SObject> oldList) {
        AccountAddressText.fill(newList, PARTY_BY_ADDRESS_FIELD, 'AccountId', LINE_SEPARATOR);
    }
}