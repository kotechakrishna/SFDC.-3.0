public class QuoteLineItemSummation {

    @InvocableMethod(label='Summation of Final Price and Quantity' description='Calculate summation of final price and quantity for unique products with lowest quantity')
    public static List<ResultWrapper> calculateSummation(List<Id> quoteIds) {
        List<ResultWrapper> results = new List<ResultWrapper>();

        List<QuoteLineItem> qliList = [SELECT Id, QuoteId, Product2Id, Quantity, Final_Price_Quoted__c
                                       FROM QuoteLineItem
                                       WHERE QuoteId IN :quoteIds];

        Map<Id, QuoteLineItem> productMap = new Map<Id, QuoteLineItem>();
        for (QuoteLineItem qli : qliList) {
            if (!productMap.containsKey(qli.Product2Id) || qli.Quantity < productMap.get(qli.Product2Id).Quantity) {
                productMap.put(qli.Product2Id, qli);
            }
        }

        Decimal totalPrice = 0;
        Decimal totalQuantity = 0;
        Decimal totalAmount = 0;
        for (QuoteLineItem qli : productMap.values()) {
            totalPrice += qli.Final_Price_Quoted__c;
            totalQuantity += qli.Quantity;
            totalAmount += qli.Final_Price_Quoted__c/1000*qli.Quantity;
        }

        ResultWrapper result = new ResultWrapper();
        result.totalPrice = totalPrice;
        result.totalQuantity = totalQuantity;
        result.totalAmount = totalAmount;
        results.add(result);

        return results;
    }

    public class ResultWrapper {
        @InvocableVariable
        public Decimal totalPrice;
        @InvocableVariable
        public Decimal totalQuantity;
        @InvocableVariable
        public Decimal totalAmount;
    }
}