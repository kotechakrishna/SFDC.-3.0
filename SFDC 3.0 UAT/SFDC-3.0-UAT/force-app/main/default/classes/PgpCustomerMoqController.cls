/**
 * [NEW - Configure Quote] Records which MOQ tier the customer chose on a Customer Accepted,
 * MOQ-Based quote. Lists the quote's MOQ tiers and flags the chosen one
 * (Quote_Line_Pricing__c.Is_Customer_Selected__c), clearing the others.
 */
public with sharing class PgpCustomerMoqController {

    public class Opt {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String product { get; set; }
        @AuraEnabled public String label { get; set; }
        @AuraEnabled public Boolean selected { get; set; }
    }

    @AuraEnabled(cacheable=false)
    public static List<Opt> getOptions(Id quoteId) {
        List<Opt> out = new List<Opt>();
        for (Quote_Line_Pricing__c p : [
            SELECT Id, MOQ_Quantity__c, Total_Price__c, Is_Customer_Selected__c,
                   Quote_Line_Item__r.Product2.Name
            FROM Quote_Line_Pricing__c
            WHERE Quote__c = :quoteId AND Is_MOQ__c = true WITH USER_MODE
            ORDER BY Quote_Line_Item__r.Product2.Name, MOQ_Number__c
        ]) {
            Opt o = new Opt();
            o.id = p.Id;
            o.product = p.Quote_Line_Item__r.Product2.Name;
            String qty = p.MOQ_Quantity__c == null ? '' : String.valueOf(p.MOQ_Quantity__c.setScale(0));
            String price = p.Total_Price__c == null ? '' : String.valueOf(p.Total_Price__c.setScale(2));
            o.label = 'MOQ ' + qty + ' pcs  @  ' + price + ' / 1000';
            o.selected = p.Is_Customer_Selected__c == true;
            out.add(o);
        }
        return out;
    }

    @AuraEnabled
    public static void selectMoq(Id quoteId, Id pricingId) {
        if (quoteId == null || pricingId == null) {
            throw new AuraHandledException('A quote and an MOQ tier are required.');
        }
        try {
            List<Quote_Line_Pricing__c> all = [
                SELECT Id, Is_Customer_Selected__c FROM Quote_Line_Pricing__c
                WHERE Quote__c = :quoteId AND Is_MOQ__c = true WITH USER_MODE
            ];
            for (Quote_Line_Pricing__c p : all) {
                p.Is_Customer_Selected__c = (p.Id == pricingId);
            }
            update as user all;
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }
}