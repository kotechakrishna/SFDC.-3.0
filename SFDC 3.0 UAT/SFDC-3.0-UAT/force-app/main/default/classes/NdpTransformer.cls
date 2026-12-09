public class NdpTransformer {

    public static NpdWrapper transformNdp(Opportunity opp){
        NpdWrapper wrapper = new NpdWrapper();
        wrapper.Opportunity_Id= opp.Id;
        wrapper.OPP_NAME= opp.Opportunity_Id__c;
         wrapper.CUSTOMER_CODE= opp.Account.AccountNumber;
         wrapper.sales_org=opp.Sales_Org__c;
         wrapper.division=opp.Division__c;
         wrapper.Ship_to=opp.Ship_to_Party__r.AccountNumber;
         wrapper.Transaction_Type=IntegrationSetup.NDP_OPP_TRANSC_TYPE;
        
        return wrapper;
    }
}