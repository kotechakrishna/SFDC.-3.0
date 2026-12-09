public without sharing class CreateCurrenyPriceBookEntries implements TriggerAction.afterInsert{
    public static void afterInsert(List<Product2> prodLst){ 
        List<CurrencyType> ctLst = [Select Id,IsoCode,IsActive from CurrencyType where isActive=true WITH System_Mode];
        
        Id pbStandardId;
        
        if (Test.isRunningTest()) {
            pbStandardId = Test.getStandardPriceBookId();
        } else {
            pbStandardId = [SELECT Id FROM PriceBook2 WHERE IsStandard = true LIMIT 1].Id;
        }
        
        if (ctLst == null || ctLst.isEmpty()) {
            return;
        }
        
        List<PricebookEntry> pbeLst = new List<PricebookEntry>();
        for(Product2 prod : prodLst){
            for(CurrencyType ct: ctLst){
                PricebookEntry pbe = new PricebookEntry(
                    Pricebook2Id = pbStandardId,
                    Product2Id = prod.Id,
                    CurrencyIsoCode = ct.IsoCode,
                    IsActive = prod.IsActive?true:false,
                    UnitPrice = 0
                );
                
                pbeLst.add(pbe); 
            }
        }
        
        if(pbeLst.size() > 0){
            insert pbeLst;   
        }
    }
}