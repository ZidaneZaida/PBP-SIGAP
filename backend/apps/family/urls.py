from django.urls import path

from apps.family.views import (
    ApproveMemberView,
    CancelInvitationView,
    CreateGroupView,
    CreateInvitationView,
    DeleteGroupView,
    JoinGroupView,
    LeaveGroupView,
    MemberAliasView,
    MembersView,
    MyGroupsView,
    MyInvitationsView,
    PendingView,
    RegenerateInviteView,
    RejectMemberView,
    RemoveMemberView,
    RespondInvitationView,
    SubmitStatusView,
    TransferAdminView,
)

app_name = "family"

urlpatterns = [
    path("family/groups/", CreateGroupView.as_view(), name="create"),
    path("family/my-groups/", MyGroupsView.as_view(), name="my-groups"),
    # Undangan berbasis ID SIGAP (pengganti alur "tambah orang lewat nomor HP").
    path("family/invitations/", MyInvitationsView.as_view(), name="my-invitations"),
    path(
        "family/invitations/<uuid:invitation_id>/respond/",
        RespondInvitationView.as_view(),
        name="respond-invitation",
    ),
    path(
        "family/groups/<uuid:group_id>/invitations/",
        CreateInvitationView.as_view(),
        name="create-invitation",
    ),
    path(
        "family/groups/<uuid:group_id>/invitations/<uuid:invitation_id>/",
        CancelInvitationView.as_view(),
        name="cancel-invitation",
    ),
    # Alias pribadi: masing-masing anggota menamai anggota lain menurut hubungannya sendiri.
    path(
        "family/groups/<uuid:group_id>/alias/<uuid:user_id>/",
        MemberAliasView.as_view(),
        name="member-alias",
    ),
    path("family/join/", JoinGroupView.as_view(), name="join"),
    path("family/groups/<uuid:group_id>/members/", MembersView.as_view(), name="members"),
    path("family/groups/<uuid:group_id>/pending/", PendingView.as_view(), name="pending"),
    path(
        "family/groups/<uuid:group_id>/members/<uuid:user_id>/approve/",
        ApproveMemberView.as_view(),
        name="approve",
    ),
    path(
        "family/groups/<uuid:group_id>/members/<uuid:user_id>/reject/",
        RejectMemberView.as_view(),
        name="reject",
    ),
    path(
        "family/groups/<uuid:group_id>/members/<uuid:user_id>/",
        RemoveMemberView.as_view(),
        name="remove-member",
    ),
    path(
        "family/groups/<uuid:group_id>/transfer-admin/",
        TransferAdminView.as_view(),
        name="transfer-admin",
    ),
    path(
        "family/groups/<uuid:group_id>/status/",
        SubmitStatusView.as_view(),
        name="status",
    ),
    path(
        "family/groups/<uuid:group_id>/regenerate-invite/",
        RegenerateInviteView.as_view(),
        name="regenerate-invite",
    ),
    path(
        "family/groups/<uuid:group_id>/leave/",
        LeaveGroupView.as_view(),
        name="leave",
    ),
    path("family/groups/<uuid:group_id>/", DeleteGroupView.as_view(), name="delete"),
]
