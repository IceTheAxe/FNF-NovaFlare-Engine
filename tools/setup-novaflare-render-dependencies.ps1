[CmdletBinding()]
param(
    [ValidateSet('Timeline', 'Resolution', 'AndroidHints', 'GcBreakdown', 'RenderAttachmentTrace', 'VSync', 'FocusCadence', 'VirtualPointer', 'RenderState', 'GenerationalGC', 'ImmixReclaim', 'ImmixMark', 'RenderThreadRepair', 'ImageCoordinates', 'Android16K', 'CairoGC')]
    [string[]]$Component = @('Resolution'),
    # 杂交 lime/openfl 已把渲染特性合进源码，旧 patch 的字节内容对不上。
    # 打开后只跳过 lime/openfl 侧的 patch；hxcpp / iris / flixel 侧保持原样。
    [switch]$HybridLibs
)

$ErrorActionPreference = 'Stop'
$workspace = Split-Path -Parent $PSScriptRoot

function Find-DependencyRoot([string]$name, [string]$marker) {
    # 杂交库把 lime / openfl 的渲染特性合进了源码：这两侧不查路径、也不打补丁
    if ($HybridLibs -and ($name -eq 'lime' -or $name -eq 'openfl')) {
        return ''
    }

    $roots = New-Object System.Collections.Generic.List[string]

    # haxelib path 对 dev 库给一行裸路径，对 git 库可能只给 -cp <路径>；
    # -L / -D / --macro 这些不是路径。
    foreach ($line in (& haxelib path $name 2>$null)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $candidate = $line.Trim().Trim('"')
        if ($candidate -match '^-cp\s+(.+)$') {
            $candidate = $matches[1].Trim().Trim('"')
        } elseif ($candidate.StartsWith('-')) {
            continue
        }
        $roots.Add($candidate)
        $parent = Split-Path -Parent $candidate
        if (-not [string]::IsNullOrWhiteSpace($parent)) { $roots.Add($parent) }
    }

    # haxelib path 给不出路径行时，按 hmm 与 haxelib 的约定位置再找一遍
    foreach ($base in @([System.IO.Path]::Combine($workspace, '.haxelib'), $env:HAXELIB_ROOT)) {
        if ([string]::IsNullOrWhiteSpace($base)) { continue }
        $roots.Add([System.IO.Path]::Combine($base, $name, 'git'))
    }

    # 用 .NET 拼路径、按文件是否存在判断：haxelib 出错时会把错误文本写进输出，
    # Join-Path / Test-Path 会把这类文本当成盘符，报 "Cannot find drive"。
    foreach ($root in $roots) {
        if ([string]::IsNullOrWhiteSpace($root)) { continue }
        if ([System.IO.File]::Exists([System.IO.Path]::Combine($root, $marker))) {
            return [System.IO.Path]::GetFullPath($root)
        }
    }

    throw "Could not find the selected $name checkout. Run hmm install in the project first."
}

function Test-DependencyPatch([string]$root, [string]$patchName, [string[]]$gitOptions = @()) {
    # 杂交模式下的 lime / openfl 没有路径，按未安装处理
    if ([string]::IsNullOrEmpty($root)) { return $false }
    $previousErrorAction = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & git -C $root @gitOptions apply --reverse --check (Join-Path $PSScriptRoot $patchName) 2>$null
        return ($LASTEXITCODE -eq 0)
    }
    finally {
        $ErrorActionPreference = $previousErrorAction
    }
}

function Install-DependencyPatch([string]$root, [string]$patchName, [string]$marker, [switch]$NormalizeLineEndings) {
    # 杂交模式下的 lime / openfl 没有路径，什么都不装
    if ([string]::IsNullOrEmpty($root)) { return }
    $patch = Join-Path $PSScriptRoot $patchName
    if ($marker -and (Test-Path -LiteralPath (Join-Path $root $marker) -PathType Leaf)) {
        & git -C $root apply --reverse --check `
            '--include=project/include/graphics/FrameTimeline.h' `
            '--include=project/src/graphics/FrameTimeline.cpp' $patch
        if ($LASTEXITCODE -ne 0) { throw "The installed $patchName schema differs from $patch in $root" }
        Write-Output "Verified $patchName schema in $root"
        return
    }
    $gitOptions = @()
    if ($NormalizeLineEndings) { $gitOptions = @('-c', 'core.autocrlf=true') }
    if (Test-DependencyPatch $root $patchName $gitOptions) {
        Write-Output "Already applied $patchName in $root"
        return
    }
    & git -C $root @gitOptions apply --check $patch
    if ($LASTEXITCODE -ne 0) { throw "Patch $patchName does not match $root" }
    & git -C $root @gitOptions apply --whitespace=nowarn $patch
    if ($LASTEXITCODE -ne 0) { throw "Could not apply $patchName in $root" }
    Write-Output "Applied $patchName in $root"
}

# 杂交 lime/openfl 把 RenderThreadRepair / ImageCoordinates / Resolution / CairoGC
# 等特性直接合进源码，旧 patch 的字节内容不再匹配。这里只短路这两侧的写入，
# Test-DependencyPatch / Install-DependencyPatch 本身的幂等逻辑一行都不动。
function Install-HybridAwareDependencyPatch([string]$root, [string]$patchName, [string]$marker = '', [switch]$NormalizeLineEndings) {
    # 杂交库把这两侧的渲染特性合进了源码，不再写入
    if ($HybridLibs -or [string]::IsNullOrEmpty($root)) {
        return
    }
    Install-DependencyPatch $root $patchName $marker -NormalizeLineEndings:$NormalizeLineEndings
}

Push-Location $workspace
try {
    $iris = Find-DependencyRoot 'hscript-iris-improved' 'src/crowplexus/hscript/Interp.hx'
    # Iris can use CRLF in the file matched by this LF patch.
    Install-DependencyPatch $iris 'hscript-iris-qualified-type-paths.patch' '' -NormalizeLineEndings
    if ('CairoGC' -in $Component) {
        $lime = Find-DependencyRoot 'lime' 'project/Build.xml'
        Install-HybridAwareDependencyPatch $lime 'lime-cairo-handle-registry.patch' ''
        $Component = @($Component | Where-Object { $_ -ne 'CairoGC' })
        if ($Component.Count -eq 0) { return }
    }
    if ('Android16K' -in $Component) {
        $runtime = Find-DependencyRoot 'hxcpp' 'toolchain/android-toolchain-clang.xml'
        Install-DependencyPatch $runtime 'hxcpp-android-16k.patch' ''
        $lime = Find-DependencyRoot 'lime' 'project/Build.xml'
        Install-HybridAwareDependencyPatch $lime 'lime-android-16k.patch' ''
        $Component = @($Component | Where-Object { $_ -ne 'Android16K' })
        if ($Component.Count -eq 0) { return }
    }
    if ('ImageCoordinates' -in $Component) {
        $flixel = Find-DependencyRoot 'flixel' 'flixel/graphics/FlxGraphic.hx'
        Install-DependencyPatch $flixel 'flixel-image-frame-coordinates.patch' ''
        $lime = Find-DependencyRoot 'lime' 'project/Build.xml'
        $sideRatioPatch = 'lime-image-compression-side-ratio.patch'
        if (-not (Test-DependencyPatch $lime $sideRatioPatch)) {
            Install-HybridAwareDependencyPatch $lime 'lime-scaled-image-decode.patch' ''
            Install-HybridAwareDependencyPatch $lime $sideRatioPatch ''
        }
        $Component = @($Component | Where-Object { $_ -ne 'ImageCoordinates' })
        if ($Component.Count -eq 0) { return }
    }
    $immixComponents = @('GenerationalGC', 'ImmixReclaim', 'ImmixMark')
    if (@($Component | Where-Object { $_ -in $immixComponents }).Count -gt 0) {
        $runtime = Find-DependencyRoot 'hxcpp' 'src/hx/gc/Immix.cpp'
        $revision = & git -C $runtime rev-parse HEAD
        if ($LASTEXITCODE -ne 0) { throw "Could not identify the selected hxcpp checkout: $runtime" }
        $legacyRevisions = @(
            '3f50506ae47aa801fd7e8ef7636ea2dd80b73254'
            'ac2af3cdc20ce3173b26a56d845a264b0a372ac3'
        )
        if ($revision -in $legacyRevisions) {
            if ('GenerationalGC' -in $Component) {
                Install-DependencyPatch $runtime 'hxcpp-immix-generational-preference.patch' ''
            }
            if ('ImmixReclaim' -in $Component) {
                Install-DependencyPatch $runtime 'hxcpp-immix-reclaim.patch' ''
            }
            if ('ImmixMark' -in $Component) {
                Install-DependencyPatch $runtime 'hxcpp-immix-mark.patch' ''
            }
        } else {
            $integrationBase = 'c3494237281cb5fd81042da9a312bc3ee2160371'
            & git -C $runtime merge-base --is-ancestor $integrationBase $revision
            if ($LASTEXITCODE -ne 0) {
                throw "The selected hxcpp checkout does not include the NovaFlare Immix integration: $revision"
            }
            $immix = Join-Path $runtime 'src/hx/gc/Immix.cpp'
            foreach ($feature in 'void __hxcpp_novaflare_configure_generational_gc(', 'allocationStartIndex(', 'MarkArrayObject(') {
                if (-not (Select-String -LiteralPath $immix -SimpleMatch $feature -Quiet)) {
                    throw "The selected hxcpp checkout is missing the integrated Immix feature $feature"
                }
            }
            & git -C $runtime diff --quiet HEAD -- src/hx/gc/Immix.cpp include/hx/GC.h toolchain/common-defines.xml
            if ($LASTEXITCODE -ne 0) { throw "Integrated Immix sources differ from the selected hxcpp revision in $runtime" }
            Write-Output "Verified integrated NovaFlare Immix patches in $runtime"
        }
        $Component = @($Component | Where-Object { $_ -notin $immixComponents })
        if ($Component.Count -eq 0) { return }
    }
    $lime = Find-DependencyRoot 'lime' 'project/Build.xml'
    $asyncTimelinePatch = 'lime-frame-timeline-async.patch'
    if (Test-DependencyPatch $lime $asyncTimelinePatch) {
        & git -C $lime apply --reverse --check '--include=project/include/graphics/FrameTimeline.h' `
            (Join-Path $PSScriptRoot 'lime-frame-timeline.patch')
        if ($LASTEXITCODE -ne 0) { throw "The installed frame timeline header differs in $lime" }
        Write-Output "Already applied $asyncTimelinePatch in $lime"
    } else {
        Install-HybridAwareDependencyPatch $lime 'lime-frame-timeline.patch' 'project/include/graphics/FrameTimeline.h'
        Install-HybridAwareDependencyPatch $lime $asyncTimelinePatch ''
    }
    $threadRepairPatch = 'lime-render-thread-repair.patch'
    $cadencePatch = 'lime-render-cadence.patch'
    $backpressurePatch = 'lime-vsync-render-backpressure.patch'
    $androidRenderPacingPatch = 'lime-android-render-pacing.patch'
    $androidDeadlinePhasePatch = 'lime-android-deadline-phase.patch'
    $androidRenderRetryPatch = 'lime-android-render-retry.patch'
    $renderRetryWaitPatch = 'lime-vsync-render-retry-wait.patch'
    $coupledRenderRetryPatch = 'lime-vsync-coupled-retry.patch'
    $stableUpdatePacingPatch = 'lime-stable-update-pacing.patch'
    $stableUpdatePacingInstalled = Test-DependencyPatch $lime $stableUpdatePacingPatch
    # Stable update pacing changes the context of the earlier coupled retry patch.
    $coupledRenderRetryInstalled = $stableUpdatePacingInstalled -or (Test-DependencyPatch $lime $coupledRenderRetryPatch)
    $renderRetryWaitInstalled = $coupledRenderRetryInstalled -or (Test-DependencyPatch $lime $renderRetryWaitPatch)
    $androidRenderRetryInstalled = $renderRetryWaitInstalled -or (Test-DependencyPatch $lime $androidRenderRetryPatch)
    $backpressureInstalled = $androidRenderRetryInstalled -or (Test-DependencyPatch $lime $androidRenderPacingPatch) -or (Test-DependencyPatch $lime $backpressurePatch)
    $cadenceInstalled = $backpressureInstalled -or (Test-DependencyPatch $lime $cadencePatch)
    $threadRepairInstalled = $cadenceInstalled -or (Test-DependencyPatch $lime $threadRepairPatch)
    $installThreadRepair = 'RenderThreadRepair' -in $Component -and !$threadRepairInstalled
    if ('Timeline' -in $Component -or 'GcBreakdown' -in $Component) {
        $runtime = Find-DependencyRoot 'hxcpp' 'src/hx/gc/Immix.cpp'
        $breakdownPatch = 'hxcpp-immix-gc-breakdown.patch'
        if (Test-DependencyPatch $runtime $breakdownPatch) {
            Write-Output "Already applied $breakdownPatch in $runtime"
        } else {
            Install-DependencyPatch $runtime 'hxcpp-immix-frame-timeline.patch' ''
            if ('GcBreakdown' -in $Component) { Install-DependencyPatch $runtime $breakdownPatch '' }
        }
    }
    if (!$threadRepairInstalled -and ('Resolution' -in $Component -or $installThreadRepair)) {
        Install-HybridAwareDependencyPatch $lime 'lime-render-target-query.patch' ''
    }
    if ('Resolution' -in $Component) {
        $openfl = Find-DependencyRoot 'openfl' 'src/openfl/display/Stage.hx'
        Install-HybridAwareDependencyPatch $openfl 'openfl-stage-render-target.patch' ''
        Install-HybridAwareDependencyPatch $openfl 'openfl-stage-filter-scale.patch' ''
    }
    if ('RenderAttachmentTrace' -in $Component) {
        $openfl = Find-DependencyRoot 'openfl' 'src/openfl/display/BitmapData.hx'
        Install-HybridAwareDependencyPatch $openfl 'openfl-bitmap-depth-trace.patch' ''
    }
    if (!$threadRepairInstalled -and ('AndroidHints' -in $Component -or $installThreadRepair)) {
        $hintPreferencePatch = 'lime-android-performance-hint-preference.patch'
        if (Test-DependencyPatch $lime $hintPreferencePatch) {
            Write-Output "Already applied $hintPreferencePatch in $lime"
        } else {
            Install-HybridAwareDependencyPatch $lime 'lime-android-performance-hints.patch' ''
            Install-HybridAwareDependencyPatch $lime $hintPreferencePatch ''
        }
        Install-HybridAwareDependencyPatch $lime 'lime-android-adpf-frame-cycles.patch' ''
    }
    if (!$threadRepairInstalled -and ('VSync' -in $Component -or $installThreadRepair)) {
        Install-HybridAwareDependencyPatch $lime 'lime-swap-interval-owner.patch' ''
    }
    if ('FocusCadence' -in $Component) {
        $flixel = Find-DependencyRoot 'flixel' 'flixel/FlxGame.hx'
        Install-DependencyPatch $flixel 'flixel-focus-draw-rate.patch' ''
    }
    if ('VirtualPointer' -in $Component) {
        Install-HybridAwareDependencyPatch $lime 'lime-sdl-touch-mouse-filter.patch' ''
    }
    if (!$threadRepairInstalled -and ('RenderState' -in $Component -or $installThreadRepair)) {
        Install-HybridAwareDependencyPatch $lime 'lime-render-state-per-batch.patch' ''
    }
    if ('RenderState' -in $Component) {
        $openfl = Find-DependencyRoot 'openfl' 'src/openfl/display3D/textures/TextureBase.hx'
        Install-HybridAwareDependencyPatch $openfl 'openfl-sampler-binding.patch' ''
        Install-HybridAwareDependencyPatch $openfl 'openfl-shader-buffer-overwrite.patch' ''
    }
    if (!$androidRenderRetryInstalled) { Install-HybridAwareDependencyPatch $lime 'lime-render-thread-build-dependencies.patch' '' }
    if ('RenderThreadRepair' -in $Component) {
        if (!$cadenceInstalled) { Install-HybridAwareDependencyPatch $lime $threadRepairPatch '' }
        if ($backpressureInstalled) {
            Write-Output "Already applied $backpressurePatch in $lime"
        } else {
            Install-HybridAwareDependencyPatch $lime $cadencePatch ''
            Install-HybridAwareDependencyPatch $lime $backpressurePatch ''
        }
        if (!$androidRenderRetryInstalled) { Install-HybridAwareDependencyPatch $lime $androidRenderPacingPatch '' }
        Install-HybridAwareDependencyPatch $lime $androidDeadlinePhasePatch ''
        if (!$renderRetryWaitInstalled) { Install-HybridAwareDependencyPatch $lime $androidRenderRetryPatch '' }
        if (!$coupledRenderRetryInstalled) { Install-HybridAwareDependencyPatch $lime $renderRetryWaitPatch '' }
        if (!$stableUpdatePacingInstalled) { Install-HybridAwareDependencyPatch $lime $coupledRenderRetryPatch '' }
        $threadedMeshPatch = 'lime-threaded-mesh-upload.patch'
        $threadedShaderPatch = 'lime-threaded-shader-inputs.patch'
        $limeShaderTicketPatch = 'lime-shader-param-ticket-reuse.patch'
        $limeCompactQuadPatch = 'lime-compact-quad-shader-attributes.patch'
        $limeProjectionPatch = 'lime-threaded-projection-matrix.patch'
        $limeProjectionInstalled = Test-DependencyPatch $lime $limeProjectionPatch
        $limeCompactQuadInstalled = $limeProjectionInstalled -or (Test-DependencyPatch $lime $limeCompactQuadPatch)
        $limeShaderTicketInstalled = $limeCompactQuadInstalled -or (Test-DependencyPatch $lime $limeShaderTicketPatch)
        if (!$limeShaderTicketInstalled -and !(Test-DependencyPatch $lime $threadedShaderPatch)) {
            if (!(Test-DependencyPatch $lime $threadedMeshPatch)) {
                Install-HybridAwareDependencyPatch $lime 'lime-threaded-quad-upload.patch' ''
            }
            Install-HybridAwareDependencyPatch $lime $threadedMeshPatch ''
        }
        if (!$limeShaderTicketInstalled) { Install-HybridAwareDependencyPatch $lime $threadedShaderPatch '' }
        if (!$limeCompactQuadInstalled) { Install-HybridAwareDependencyPatch $lime $limeShaderTicketPatch '' }
        if (!$limeProjectionInstalled) { Install-HybridAwareDependencyPatch $lime $limeCompactQuadPatch '' }
        Install-HybridAwareDependencyPatch $lime $limeProjectionPatch ''
        Install-HybridAwareDependencyPatch $lime 'lime-shader-binding-locations.patch' ''
        $openfl = Find-DependencyRoot 'openfl' 'src/openfl/display3D/textures/TextureBase.hx'
        Install-HybridAwareDependencyPatch $openfl 'openfl-queued-texture-upload.patch' ''
        $threadedQuadPatch = 'openfl-threaded-quad-upload.patch'
        $threadedTrianglePatch = 'openfl-threaded-triangle-upload.patch'
        $threadedTilePatch = 'openfl-threaded-tile-upload.patch'
        if (!(Test-DependencyPatch $openfl $threadedTrianglePatch) -and !(Test-DependencyPatch $openfl $threadedTilePatch)) {
            if (!(Test-DependencyPatch $openfl $threadedQuadPatch)) {
                Install-HybridAwareDependencyPatch $openfl 'openfl-quad-upload-size.patch' ''
            }
            Install-HybridAwareDependencyPatch $openfl $threadedQuadPatch ''
        }
        Install-HybridAwareDependencyPatch $openfl $threadedTrianglePatch ''
        Install-HybridAwareDependencyPatch $openfl $threadedTilePatch ''
        $openflShaderTicketPatch = 'openfl-shader-param-ticket-reuse.patch'
        $openflCompactQuadPatch = 'openfl-compact-quad-shader-attributes.patch'
        $openflProjectionPatch = 'openfl-threaded-projection-matrix.patch'
        if (!(Test-DependencyPatch $openfl $openflProjectionPatch)) {
            if (!(Test-DependencyPatch $openfl $openflCompactQuadPatch)) {
                if (!(Test-DependencyPatch $openfl $openflShaderTicketPatch)) {
                    Install-HybridAwareDependencyPatch $openfl 'openfl-threaded-shader-inputs.patch' ''
                }
                Install-HybridAwareDependencyPatch $openfl $openflShaderTicketPatch ''
            }
            Install-HybridAwareDependencyPatch $openfl $openflCompactQuadPatch ''
        }
        Install-HybridAwareDependencyPatch $openfl 'openfl-threaded-uniform-matrix.patch' ''
        Install-HybridAwareDependencyPatch $openfl $openflProjectionPatch ''
        $flixel = Find-DependencyRoot 'flixel' 'flixel/FlxG.hx'
        Install-DependencyPatch $flixel 'flixel-render-cadence.patch' ''
        Install-DependencyPatch $flixel 'flixel-compact-quad-shader-attributes.patch' ''
        Install-DependencyPatch $flixel 'flixel-color-matrix-filter-cache.patch' ''
        $textureReservePatch = 'lime-texture-name-reserve.patch'
        $idleRefillPatch = 'lime-idle-name-refill.patch'
        $driverTimingPatch = 'lime-driver-command-timing.patch'
        $driverTimingInstalled = Test-DependencyPatch $lime $driverTimingPatch
        if (!$driverTimingInstalled) { Install-HybridAwareDependencyPatch $lime 'lime-frame-gpu-usage.patch' '' }
        $idleRefillInstalled = $driverTimingInstalled -or (Test-DependencyPatch $lime $idleRefillPatch)
        $textureReserveInstalled = $idleRefillInstalled -or (Test-DependencyPatch $lime $textureReservePatch)
        if (!$textureReserveInstalled) { Install-HybridAwareDependencyPatch $lime 'lime-buffer-name-reserve.patch' '' }
        if (!$idleRefillInstalled) { Install-HybridAwareDependencyPatch $lime $textureReservePatch '' }
        if (!$driverTimingInstalled) { Install-HybridAwareDependencyPatch $lime $idleRefillPatch '' }
        Install-HybridAwareDependencyPatch $lime $driverTimingPatch ''
        Install-HybridAwareDependencyPatch $openfl 'openfl-stage-frame-dispatch.patch' ''
        if ($stableUpdatePacingInstalled) {
            Write-Output "Already applied $stableUpdatePacingPatch in $lime"
        } else {
            Install-HybridAwareDependencyPatch $lime $stableUpdatePacingPatch ''
        }
    }

    if ($HybridLibs) {
        Write-Output 'Hybrid lime/openfl: lime and openfl patches are provided by the library branches'
    }
}
finally {
    Pop-Location
}
