public without sharing class QuoteLineItemTriggerHandler implements TriggerAction.AfterUpdate {
    // Static variable to prevent recursion
    private static Boolean isAfterUpdateInProgress = false;

    // Implement the afterUpdate method as required by the TriggerAction.AfterUpdate interface
    public void afterUpdate(List<SObject> newList, List<SObject> oldList) {
        if (isAfterUpdateInProgress) return;
        isAfterUpdateInProgress = true;

        try {
            List<QuoteLineItem> updatedQlItems = (List<QuoteLineItem>) newList;
            Map<String, Id> newPrimaryByQuoteProduct = new Map<String, Id>();

            // Track new primaries set by users
            for (QuoteLineItem qli : updatedQlItems) {
                if (qli.Product2Id != null && qli.QuoteId != null && qli.Is_Primary__c) {
                    // Properly form the key to ensure it's identifiable
                    String key = qli.QuoteId + '-' + qli.Product2Id;
                    newPrimaryByQuoteProduct.put(key, qli.Id);
                }
            }

            List<QuoteLineItem> qlisToUncheck = new List<QuoteLineItem>();

            for (String key : newPrimaryByQuoteProduct.keySet()) {
                Id primaryQliId = newPrimaryByQuoteProduct.get(key);
                List<String> keyParts = key.split('-');

                // Ensure split results match expected ID structure before converting
                if (keyParts.size() == 2) {
                    Id quoteId = Id.valueOf(keyParts[0]);
                    Id productId = Id.valueOf(keyParts[1]);

                    // Query to find all quote line items with the same quote and product
                    List<QuoteLineItem> qlis = [SELECT Id, Is_Primary__c FROM QuoteLineItem
                                                WHERE QuoteId = :quoteId
                                                AND Product2Id = :productId
                                                AND Id != :primaryQliId];
                    
                    // Uncheck any others for the same product and quote
                    for (QuoteLineItem qli : qlis) {
                        if (qli.Is_Primary__c) {
                            qli.Is_Primary__c = false;
                            qlisToUncheck.add(qli);
                        }
                    }
                }
            }

            // Perform the update for quote line items that need their Is_Primary__c field unchecked
            if (!qlisToUncheck.isEmpty()) {
                update qlisToUncheck;
            }
        } finally {
            isAfterUpdateInProgress = false;
        }
    }
}