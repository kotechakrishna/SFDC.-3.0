public class QuotePriceResponseHandler {
    // Configure Quote: time of the last SAP price response per line. Written only once the
    // field exists (it is pending in pgp-quote-config-fields), so this compiles without it.
    private static final String SYNC_STAMP_FIELD = 'Last_SAP_Sync__c';
    private static final Boolean HAS_SYNC_STAMP =
        QuoteLineItem.SObjectType.getDescribe().fields.getMap().containsKey(SYNC_STAMP_FIELD.toLowerCase());

    public static String updateQliPrice(String jsonResponse) {
        String message = '';
        Map<String, Object> parsedJson = (Map<String, Object>) JSON.deserializeUntyped(jsonResponse);

            // Retrieve the ET_PRICE_LINE object
            Object etPriceLine = parsedJson.get('ET_PRICE_LINE');

            if (etPriceLine instanceof String) {
                // Failure case
                if (parsedJson.containsKey('E_RETURN')) {
                    Map<String, Object> eReturn = (Map<String, Object>) parsedJson.get('E_RETURN');
                    System.debug('Failure: ' + eReturn.get('MESSAGE'));
                    message = 'Failure: ' + eReturn.get('MESSAGE');
                    return message;
                }
            } else if (etPriceLine instanceof Map<String, Object>){
                // Deserialize the JSON response into the response wrapper class
                QuotePriceResponseWrapper responseWrapper = (QuotePriceResponseWrapper) JSON.deserialize(jsonResponse, QuotePriceResponseWrapper.class);
        
                // Check if ET_PRICE_LINE is null or empty
                if (responseWrapper.ET_PRICE_LINE == null) {
                    // Handle error case
                    //Nebula.Logger logger = new Nebula.Logger();
                    Nebula.Logger.error(responseWrapper.E_RETURN.MESSAGE);
                    String errorMessage = responseWrapper.E_RETURN.MESSAGE;
                    System.debug('Error: ' + errorMessage);
                    message = 'Error: ' + errorMessage;
                    Nebula.Logger.saveLog();
                    return message; // Exit the method if there's an error
                }
                System.debug('error body: '+responseWrapper.E_RETURN);
        
                // Success case: ET_PRICE_LINE is not null
                Map<String, List<QuotePriceResponseWrapper.cls_item>> itemMap = new Map<String, List<QuotePriceResponseWrapper.cls_item>>();
        
                // Process each item in the ET_PRICE_LINE list
                for (QuotePriceResponseWrapper.cls_item item : responseWrapper.ET_PRICE_LINE.item) {
                    // Add item to the map using ITM_NUMBER as the key
                    if (!itemMap.containsKey(item.QLIID)) {
                        itemMap.put(item.QLIID, new List<QuotePriceResponseWrapper.cls_item>());
                    }
                    itemMap.get(item.QLIID).add(item);
                }
                System.debug('ItemMap: '+itemMap);
        
                // Example of using the map to update QuoteLineItems
                List<QuoteLineItem> qliUpdates = new List<QuoteLineItem>();
                for (String QLIID : itemMap.keySet()) {
                    List<QuotePriceResponseWrapper.cls_item> items = itemMap.get(QLIID);
                    QuoteLineItem qli = createQLI(QLIID, items);
                    qliUpdates.add(qli);
                    // Assuming you want to update a QuoteLineItem for each itemNumber
                    /*for (QuotePriceResponseWrapper.cls_item item : items) {
                        QuoteLineItem qli = createQLI(item);
                        qliUpdates.add(qli);
                    }*/
                }
        
                
                if (!qliUpdates.isEmpty()) {
                    Database.SaveResult[] srList = Database.update(qliUpdates, false);

                    for (Database.SaveResult sr : srList) {
                        if (sr.isSuccess()) {
                            message = 'Success: Prices Updated';
                            //ProductResponseWrapper prodRes = new ProductResponseWrapper('success', 'Record Created', sr.getId());
                            //responseList.add(prodRes);
                        }
                        else {  
                            message = 'Error: ';
                            Nebula.Logger.error('Error in saving the records');
                            for(Database.Error err : sr.getErrors()) {
                                //ProductResponseWrapper prodRes = new ProductResponseWrapper('error', err.getMessage(), null);
                                //responseList.add(prodRes);
                                message = message + sr.getId() + ': ' + err.getMessage() + '||';
                            }
                            Nebula.Logger.saveLog();
                        }
                    }

                    //update qliUpdates;
                }
            }
        return message;
    }

    private static QuoteLineItem createQLI(Id QLIID, List<QuotePriceResponseWrapper.cls_item> items) {
    QuoteLineItem qli = new QuoteLineItem();
    
    
    qli.Id = QLIID;
    
        For(QuotePriceResponseWrapper.cls_item item : items){
            
            // prices per 1,000 pcs (09-Oct-2026: was TOTAL_AMOUNT = amount for the whole quantity)
            // Z000 = the customer price SAP returns today (seen 09-Oct-2026); confirm with CPI
            if (item.COND_TYPE == 'A000' || item.COND_TYPE == 'Z000') {
                qli.Base_Price_PGL__c = per1000(item);
            } else if (item.COND_TYPE == 'B000') {
                qli.Warehousing_Chgs__c = per1000(item);
            } else if (item.COND_TYPE == 'C000') {
                qli.Packing_Charges__c = per1000(item);
            } else if (item.COND_TYPE == 'D000') {
                qli.Inland_India_Charges__c = per1000(item);
            } else if (item.COND_TYPE == 'F000') {
                qli.Add_Freight_Charge__c = per1000(item);
            } else if (item.COND_TYPE == 'G000') {
                qli.Freight_Cost_Recvery__c = per1000(item);
            } else if (item.COND_TYPE == 'G001') {
                qli.Freight_Oth_Charg__c = per1000(item);
            } else if (item.COND_TYPE == 'G002') {
                qli.US_Freight_Per1000__c = per1000(item);
            } else if (item.COND_TYPE == 'I000') {
                qli.Pallet_Charges__c = per1000(item);
            } else if (item.COND_TYPE == 'J000') {
                qli.Decoration_charges__c = per1000(item);
            } else if (item.COND_TYPE == 'G003') {
                qli.CFR_DDP_DAT_Price__c = per1000(item);
            }
        }
        if (HAS_SYNC_STAMP) {
            qli.put(SYNC_STAMP_FIELD, System.now());
        }

    return qli;
}

    /**
     * Condition price per 1,000 pcs: COND_VALUE per COND_P_UNT (e.g. 5,27,360 per 1000);
     * without a pricing unit, TOTAL_AMOUNT / QTY x 1000; last resort TOTAL_AMOUNT as sent.
     */
    @TestVisible
    private static Decimal per1000(QuotePriceResponseWrapper.cls_item item) {
        Decimal rate = toNumber(item.COND_VALUE);
        Decimal unit = toNumber(item.COND_P_UNT);
        if (rate != null && unit != null && unit != 0) {
            return (rate / unit * 1000).setScale(2, System.RoundingMode.HALF_UP);
        }
        Decimal total = toNumber(item.TOTAL_AMOUNT);
        Decimal qty = toNumber(item.QTY);
        if (total != null && qty != null && qty != 0) {
            return (total / qty * 1000).setScale(2, System.RoundingMode.HALF_UP);
        }
        return total;
    }

    /** SAP number text to Decimal: blank = null, thousands commas removed, trailing minus ("12.00-") = negative. */
    @TestVisible
    private static Decimal toNumber(String raw) {
        if (String.isBlank(raw)) {
            return null;
        }
        String s = raw.trim().replace(',', '');
        Boolean negative = s.endsWith('-');
        if (negative) {
            s = s.removeEnd('-');
        }
        try {
            Decimal d = Decimal.valueOf(s);
            return negative ? -d : d;
        } catch (Exception e) {
            return null;
        }
    }
}