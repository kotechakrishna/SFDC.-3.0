/**
* ─────────────────────────────────────────────────────────────────────────────────────────────────
* @Author         PwC India
* @Class          AddCampaignMembers
* @TestClass      AddCampaignMembersTest
* @CreatedDateBy  05/03/2025
* @CreatedBy	  Purvi Dewangan
* ──────────────────────────────────────────────────────────────────────────────────────────────────
*/
public with sharing class AddCampaignMembers implements TriggerAction.AfterInsert{
    private static Map<String,List<Id>> mapOfStrLeadConId = new Map<String,List<Id>>();
    private static Map<String,List<Campaign>> mapOfStrCamp = new Map<String,List<Campaign>>();
    private static Set<String> regSet = new Set<String>();
    private static Set<String> regOnlySet = new Set<String>();
    private static Set<String> lobSet = new Set<String>();
    private static Set<String> lobOnlySet = new Set<String>();
    private static Set<CampaignMember> campMemSet = new Set<CampaignMember>();
    
    public static void afterInsert(List<Campaign> campLst){        
		for(Campaign camp: campLst){
			 
                String str = camp.Region__c+':'+camp.Line_of_Business__c;
                if(mapOfStrCamp.containsKey(str)){
                    List<Campaign> relCampLst = mapOfStrCamp.get(str);
                    relCampLst.add(camp);
                    mapOfStrCamp.put(str,relCampLst);
                }else{
                    mapOfStrCamp.put(str,new List<Campaign>{camp});
                }
            
            if(String.isNotBlank(camp.Region__c) && String.isNotBlank(camp.Line_of_Business__c)){
                regSet.add(camp.Region__c);
                lobSet.add(camp.Line_of_Business__c);
            }else if(String.isNotBlank(camp.Region__c) && String.isBlank(camp.Line_of_Business__c)){
                regOnlySet.add(camp.Region__c);
            }else if(String.isBlank(camp.Region__c) && String.isNotBlank(camp.Line_of_Business__c)){
               lobOnlySet.add(camp.Line_of_Business__c);
            }
        }
        
        getFilteredLead();
        getFilteredContact();
        processFilteredLst();
        
        System.debug(mapOfStrCamp);
        System.debug(mapOfStrLeadConId);
        System.debug(campMemSet);
        
        if(campMemSet.size() >0){
           Insert as user new List<CampaignMember>(campMemSet);
        }
    }
    
    private static void getFilteredLead(){
        if(regSet!=null && regSet.size() >0 && lobSet!=null && lobSet.size() >0){
            List<Lead> leadlst = [Select Id,Region__c,Lob__c from Lead where Region__c IN: regSet and Lob__c IN: lobSet and isConverted = false];
            addLeadToMap(true,true,leadlst); 
        }
        if(regOnlySet!=null && regOnlySet.size() >0){ 
			List<Lead> leadlst = [Select Id,Region__c from Lead where Region__c IN: regOnlySet and isConverted = false];
             addLeadToMap(true,false,leadlst);     
        }
        if(lobOnlySet!=null && lobOnlySet.size() >0){ 
            List<Lead> leadlst =  [Select Id,Region__c,Lob__c from Lead where Lob__c IN: lobOnlySet and isConverted = false];
            addLeadToMap(false,true,leadlst);
        }
    }
    
    private static void addLeadToMap(Boolean isRegionAvailable, Boolean isLobAvailable, List<Lead> leadLst){
        for(Lead lead:leadlst){
            String lob = isLobAvailable?lead.lob__c:null;
            String region = isRegionAvailable?lead.Region__c:null;
            String str = region+':'+lob; 
            if(mapOfStrLeadConId.containsKey(str)){
                List<Id> relLeadIdLst = mapOfStrLeadConId.get(str);
                relLeadIdLst.add(lead.Id);
                mapOfStrLeadConId.put(str,relLeadIdLst);
            }else{
                mapOfStrLeadConId.put(str,new List<Id>{lead.Id});
            }
        }   
    }
    
    private static void getFilteredContact(){
        List<Account> accLst = new List<Account>();
        if(regSet!=null && regSet.size() >0 && lobSet!=null && lobSet.size() >0){
            for(Account acc:[Select Id,Region__c,(Select Id from contacts),(Select Id, Lob__c from Opportunities where lob__c IN :lobSet) from Account where region__c IN :regSet]){
                Map<Id,Contact> conMap = new Map<Id,Contact>(acc.contacts);
                if(acc.Opportunities.size() > 0){
                    for(Opportunity opp : acc.Opportunities){
                        String str = acc.Region__c+':'+opp.Lob__c;
                        addContactToMap(conMap,str);
                    }
                }
            }
        }
        if(regOnlySet!=null && regOnlySet.size() >0){
            for(Account acc: [Select Id, Region__c,(Select Id from contacts) from Account where Region__c IN: regOnlySet]){
                Map<Id,Contact> conMap = new Map<Id,Contact>(acc.contacts);
                String str = acc.Region__c+':'+null;
                addContactToMap(conMap,str);
            }
        }
        if(lobOnlySet!=null && lobOnlySet.size() >0){
            for(Account acc: [Select Id,(Select Id from contacts),(Select Id, Lob__c from Opportunities where lob__c IN :lobOnlySet) from Account]){
                Map<Id,Contact> conMap = new Map<Id,Contact>(acc.contacts);
                if(acc.Opportunities.size() > 0){
                    for(Opportunity opp : acc.Opportunities){
                        String str = null+':'+opp.Lob__c;
                        addContactToMap(conMap,str);
                    }
                }
            }
        }
        
    }
    
    private static void addContactToMap(Map<Id,Contact> conMap, String str){
        if(conMap.size() >0 && mapOfStrLeadConId.containsKey(str)){
            List<Id> relConLst = mapOfStrLeadConId.get(str);
            relConLst.addAll(conMap.KeySet());
            mapOfStrLeadConId.put(str,relConLst);
        }else if(conMap.size() >0){
            mapOfStrLeadConId.put(str,new List<Id>(conMap.KeySet()));
        }
    }
    
    private static void processFilteredLst(){
        
        for(String str : mapOfStrCamp.KeySet()){            
            if(mapOfStrLeadConId.containsKey(str)){
                addCampaignMembers(mapOfStrCamp.get(str),mapOfStrLeadConId.get(str));
            }
        }
    }
    
    private static void addCampaignMembers(List<Campaign> campLst, List<Id> leadConLst){
        for(Campaign camp: campLst){
            for(Id i: leadConLst){
                CampaignMember campMem = new CampaignMember();
                campMem.CampaignId =  camp.Id;
                
                switch on i.getSObjectType().getDescribe().getName() {
                    when 'Contact' {
                       campMem.ContactId =  i;
                    }
                    when 'Lead' {
                       campMem.LeadId =  i;
                    }
                }
                campMemSet.add(campMem);
            }
        }
    }
}