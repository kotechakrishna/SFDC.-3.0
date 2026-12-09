public class QuotePiceRequestWrapper {
    public String QuoteId;
    public String Name; // Quote name
    public String Sales_Org;
    public String Sales_Group;
    public String Sales_Office;
    public String Distributor_Channel;
    public String Division;
    public String Sold_to;
    public String Ship_To;
    public String Inco_Location;
    public String Inco_Term;
    public String Payment_Terms;
    public string ORDER_TYPE;
    public string CUST_REF_PO;
    public string CUST_REF_PODATE;
    
    public List<QuoteLineItem> quoteLineItems; // List of quote line items

    public class QuoteLineItem {
        public String qliId;
        public String ProductCode; // Product Code
        public Decimal quantity; // Quantity
        public String Plant; // Plant information
        public String Storage_Location;
        public String Shipping_point;
        public string UOM;

        // Constructor
        public QuoteLineItem(SObject qli) {
            this.qliId = (String)qli.get('Id');
            this.ProductCode = (String)qli.getSObject('product2').get('ProductCode');
            this.quantity = (Decimal)qli.get('quantity');
            this.Plant = (String)qli.get('plant__c');
            this.Storage_Location = (String)qli.get('Storage_location__c');
            this.Shipping_point = (String)qli.get('Shipping_point__c');
            //this.UOM = 'EA';
            this.UOM = (String)qli.getSObject('product2').get('QuantityUnitOfMeasure');
        }
    }

    // Constructor
    public QuotePiceRequestWrapper(Quote quote, List<QuoteLineItem> quoteLineItems) {
        this.QuoteId = quote.Id;
        this.Name = quote.name;
        this.Sales_Org = quote.Sales_Org__c;
    	this.Sales_Group = quote.Sales_Group__c;
    	this.Sales_Office = quote.Sales_Office__c;
    	this.Distributor_Channel = quote.Distributor_Channel__c;
    	this.Division = quote.Division__c;
    	this.Sold_to = quote.Sold_to__c;
    	this.Ship_To = quote.Ship_To_Party__r.AccountNumber;
    	this.Inco_Location = quote.Inco_Location__c;
    	this.Inco_Term = quote.Inco_Term__c;
    	//this.Inco_Term = 'FOR';
    	this.Payment_Terms = quote.Payment_Terms__c;
        this.quoteLineItems = quoteLineItems;
        this.ORDER_TYPE = quote.Order_Type__c;
        this.CUST_REF_PODATE = '';
        this.CUST_REF_PO = '';
    }

}