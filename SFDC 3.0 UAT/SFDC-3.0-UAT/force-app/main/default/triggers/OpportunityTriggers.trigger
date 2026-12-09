trigger OpportunityTriggers on Opportunity (before insert) {

	Id currentUserId = UserInfo.getUserId();

    User currentUser = [SELECT Id, Name, ManagerId FROM User WHERE Id = :currentUserId LIMIT 1];
    System.debug('Current User: ' + currentUser.Name + ', ManagerId: ' + currentUser.ManagerId);

    if(currentUser.ManagerId != null){
        List<Group> managerGroups = [SELECT Id, Name, RelatedId FROM Group WHERE RelatedId = :currentUser.Id];
        
        if(managerGroups.isEmpty()){
            System.debug('No Manager Group found for ManagerId: ' + currentUser.ManagerId);
            
            // Additional debug: check all groups related to manager by RelatedId (any type)
            List<Group> allGroupsForManager = [SELECT Id, Name, Type, RelatedId FROM Group WHERE RelatedId = :currentUser.ManagerId];
            System.debug('Groups found for manager (any type): ' + allGroupsForManager);
            
        } else {
            for(Group g : managerGroups){
                System.debug('Manager Group found: Id=' + g.Id + ', Name=' + g.Name);

                // Query and log the Group Members for verification
                List<GroupMember> groupMembers = [SELECT Id, UserOrGroupId, GroupId FROM GroupMember WHERE GroupId = :g.Id];
                System.debug('Members of Manager Group ' + g.Name + ': ' + groupMembers);
            }
        }
    } else {
        System.debug('Manager not assigned for user: ' + currentUser.Id);
    }

}