"""Create a D365 F&O Visual Studio solution and project with objects grouped by type.

Usage:
  python -I vsproj.py [--repo <GitRepoPath>] <ProjectName> <Package> <AxType\\ObjectName> [<AxType\\ObjectName> ...]

Location depends on source control:
  Git:  a folder in ~/source/repos with a .git folder and D365 or FO in its name (e.g. IWG-D365FO-Core), or --repo.
        Writes <repo>/Projects/<ProjectName>.sln and <repo>/Projects/<ProjectName>/<ProjectName>.rnrproj.
  TFVC: no such Git repo. Writes ~/source/repos/<ProjectName>/<ProjectName>.sln and <ProjectName>.rnrproj.
Model name, layer and display name come from K:/AosService/PackagesLocalDirectory/<Package>/Descriptor.
Existing project files are not overwritten.
"""
import os, re, sys, uuid

ROOT = 'K:/AosService/PackagesLocalDirectory'
LAYERS = ['SYS', 'SYP', 'GLS', 'GLP', 'FPK', 'FPP', 'SLN', 'SLP', 'ISV', 'ISP', 'VAR', 'VAP', 'CUS', 'CUP', 'USR', 'USP']
FOLDERS = {
    'AxClass': 'Classes', 'AxTable': 'Tables', 'AxTableExtension': 'Table Extensions',
    'AxForm': 'Forms', 'AxFormExtension': 'Form Extensions', 'AxEdt': 'Extended Data Types',
    'AxEdtExtension': 'Extended Data Type Extensions', 'AxEnum': 'Base Enums', 'AxEnumExtension': 'Base Enum Extensions',
    'AxLabelFile': 'Label Files', 'AxMenuItemDisplay': 'Display Menu Items', 'AxMenuItemAction': 'Action Menu Items',
    'AxMenuItemOutput': 'Output Menu Items', 'AxMenuExtension': 'Menu Extensions', 'AxQuery': 'Queries',
    'AxView': 'Views', 'AxDataEntityView': 'Data Entities', 'AxDataEntityViewExtension': 'Data Entity Extensions',
    'AxSecurityPrivilege': 'Security Privileges', 'AxSecurityDuty': 'Security Duties', 'AxSecurityRole': 'Security Roles',
    'AxSecurityDutyExtension': 'Security Duty Extensions', 'AxSecurityRoleExtension': 'Security Role Extensions',
    'AxReport': 'Reports', 'AxService': 'Services', 'AxServiceGroup': 'Service Groups', 'AxMap': 'Maps',
}


def descriptor(package):
    d = os.path.join(ROOT, package, 'Descriptor')
    x = open(os.path.join(d, next(f for f in os.listdir(d) if f.endswith('.xml'))), encoding='utf-8-sig').read()
    get = lambda tag: re.search(f'<{tag}>([^<]*)', x)[1]
    return get('Name'), LAYERS[int(get('Layer'))], get('DisplayName')


def git_repo():
    repos = os.path.expanduser('~/source/repos')
    hits = [e.path for e in os.scandir(repos)
            if e.is_dir() and os.path.isdir(os.path.join(e.path, '.git')) and re.search(r'd365|(^|[^a-z])fo([^a-z]|$)', e.name, re.I)]
    if len(hits) > 1:
        sys.exit('Several Git repos match; pass --repo:\n' + '\n'.join(hits))
    return hits[0] if hits else None


def main(a):
    repo = None
    if a[:1] == ['--repo']:
        repo, a = a[1], a[2:]
    if len(a) < 3:
        sys.exit(__doc__)
    name, package, items = a[0], a[1], a[2:]
    model, layer, display = descriptor(package)
    repo = repo or git_repo()
    if repo:
        sln_dir = os.path.join(repo, 'Projects')
        proj_dir = os.path.join(sln_dir, name)
        proj_rel = f'{name}\\{name}.rnrproj'
    else:
        sln_dir = proj_dir = os.path.expanduser(f'~/source/repos/{name}')
        proj_rel = f'{name}.rnrproj'
    proj, sln = os.path.join(proj_dir, name + '.rnrproj'), os.path.join(sln_dir, name + '.sln')
    if os.path.exists(proj) or os.path.exists(sln):
        sys.exit(f'{sln}: project already exists')
    os.makedirs(proj_dir, exist_ok=True)
    pguid, sguid = str(uuid.uuid4()), str(uuid.uuid4()).upper()

    content, folders = [], set()
    for it in sorted(items, key=lambda s: s.replace('/', '\\')):
        axtype, obj = it.replace('/', '\\').split('\\', 1)
        folder = FOLDERS.get(axtype, axtype)
        folders.add(folder)
        content.append(f'''    <Content Include="{axtype}\\{obj}">
      <SubType>Content</SubType>
      <Name>{obj}</Name>
      <Link>{folder}\\{obj}</Link>
    </Content>''')
    folder_items = '\n'.join(f'    <Folder Include="{f}\\" />' for f in sorted(folders))

    open(proj, 'w', encoding='utf-8').write(f'''<?xml version="1.0" encoding="utf-8"?>
<Project ToolsVersion="14.0" DefaultTargets="Build" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <Configuration Condition=" '$(Configuration)' == '' ">Debug</Configuration>
    <Platform Condition=" '$(Platform)' == '' ">AnyCPU</Platform>
    <BuildTasksDirectory Condition=" '$(BuildTasksDirectory)' == ''">$(MSBuildProgramFiles32)\\MSBuild\\Microsoft\\Dynamics\\AX</BuildTasksDirectory>
    <Model>{model}</Model>
    <TargetFrameworkVersion>v4.6</TargetFrameworkVersion>
    <OutputPath>bin</OutputPath>
    <SchemaVersion>2.0</SchemaVersion>
    <GenerateCrossReferences>True</GenerateCrossReferences>
    <RunAppCheckerRules>False</RunAppCheckerRules>
    <LogAppcheckerDiagsAsErrors>False</LogAppcheckerDiagsAsErrors>
    <DeployOnline>False</DeployOnline>
    <ProjectGuid>{{{pguid}}}</ProjectGuid>
    <Name>{name}</Name>
    <RootNamespace>{name}</RootNamespace>
    <StartupType>Class</StartupType>
  </PropertyGroup>
  <PropertyGroup Condition="'$(Configuration)|$(Platform)' == 'Debug|AnyCPU'">
    <Configuration>Debug</Configuration>
    <DBSyncInBuild>False</DBSyncInBuild>
    <GenerateFormAdaptors>False</GenerateFormAdaptors>
    <Company>
    </Company>
    <Partition>initial</Partition>
    <PlatformTarget>AnyCPU</PlatformTarget>
    <DataEntityExpandParentChildRelations>False</DataEntityExpandParentChildRelations>
    <DataEntityUseLabelTextAsFieldName>False</DataEntityUseLabelTextAsFieldName>
  </PropertyGroup>
  <PropertyGroup Condition=" '$(Configuration)' == 'Debug' ">
    <DebugSymbols>true</DebugSymbols>
    <EnableUnmanagedDebugging>false</EnableUnmanagedDebugging>
  </PropertyGroup>
  <ItemGroup>
{chr(10).join(content)}
  </ItemGroup>
  <ItemGroup>
{folder_items}
  </ItemGroup>
  <Import Project="$(MSBuildBinPath)\\Microsoft.Common.targets" />
  <Import Project="$(BuildTasksDirectory)\\Microsoft.Dynamics.Framework.Tools.BuildTasks.17.0.targets" />
</Project>
''')

    pg = pguid.upper()
    open(sln, 'w', encoding='utf-8-sig').write(f'''
Microsoft Visual Studio Solution File, Format Version 12.00
# Visual Studio Version 17
VisualStudioVersion = 17.14.37328.6
MinimumVisualStudioVersion = 10.0.40219.1
Project("{{FC65038C-1B2F-41E1-A629-BED71D161FFF}}") = "{name} ({layer}) [{display}]", "{proj_rel}", "{{{pg}}}"
EndProject
Global
\tGlobalSection(SolutionConfigurationPlatforms) = preSolution
\t\tDebug|Any CPU = Debug|Any CPU
\tEndGlobalSection
\tGlobalSection(ProjectConfigurationPlatforms) = postSolution
\t\t{{{pg}}}.Debug|Any CPU.ActiveCfg = Debug|Any CPU
\t\t{{{pg}}}.Debug|Any CPU.Build.0 = Debug|Any CPU
\tEndGlobalSection
\tGlobalSection(SolutionProperties) = preSolution
\t\tHideSolutionNode = FALSE
\tEndGlobalSection
\tGlobalSection(ExtensibilityGlobals) = postSolution
\t\tSolutionGuid = {{{sguid}}}
\tEndGlobalSection
EndGlobal
'''.replace('\n', '\r\n'))
    print(sln)
    print(proj)


if __name__ == '__main__':
    main(sys.argv[1:])
