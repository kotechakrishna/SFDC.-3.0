public class SalesAreaWrapper {
    public String Account { get; set; }
    public String Payment_Terms { get; set; }
    public String Sales_Org { get; set; }
    public String Distribution_Channel { get; set; }
    public String Division { get; set; }
    public String Sales_District { get; set; }
    public String Customer_Group { get; set; }
    public String Sales_Office { get; set; }
    public String Sales_Group { get; set; }
    public Integer Order_Probability { get; set; }
    public String Cust_Pricing_Procedure { get; set; }
    public String Delivery_Priority { get; set; }
    public Boolean Order_Combination { get; set; }
    public String Delivering_Plant { get; set; }
    public String Shipping_Condition { get; set; }
    public String Invoice_List_Schedule { get; set; }
    public String Inco_Terms { get; set; }
    public String Incoterm_Location { get; set; }
    public String Inco_Terms_Location_ID_1 { get; set; }
    public String Acct_Assignment_Group { get; set; }
    public Decimal Over_Tolerance { get; set; }
    public Decimal Under_Tolerance { get; set; }
    public String Customer_Group1 { get; set; }
    public String Customer_Group2 { get; set; }
    public String Customer_Group3 { get; set; }
    public String Customer_Group4 { get; set; }
    public String Customer_Group5 { get; set; }
    public String Sales_Currency { get; set; }
    public String Billing_Block { get; set; }
    public String Delivery_Block { get; set; }
    public String Order_Block { get; set; }
    public Boolean Deactive { get; set; }
    public String Customer_Classification { get; set; }
    public String Shipping_Instructions { get; set; }
    public String Selection_for_Shipping { get; set; }
    public String Shipping_Mark { get; set; }
    public String Notify_Party { get; set; }
    public String Marketing_Notes { get; set; }
    public String Product_Proposal_Items { get; set; }
    public String Additional_Terms { get; set; }
    public String Printed_Doc_Notes_External { get; set; }
    public String Header_Note_1 { get; set; }

    public List<PartnerFunctionWrapper> PartnerFunctions { get; set; }

    public SalesAreaWrapper() {
        this.PartnerFunctions = new List<PartnerFunctionWrapper>();
    }
    // Partner_Function__c
    public class PartnerFunctionWrapper {
        public String Partner_Function { get; set; }
        public String Sales_Area { get; set; }
        public String Business_Partner { get; set; }
        public String Business_Partner_SAP_Code { get; set; }   // AccountNumber of the Business Partner
    }
}