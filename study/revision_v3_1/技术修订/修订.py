from pathlib import Path
import re
base=Path(__file__).resolve().parent
root=base.parent
editions={'改写定稿':'润色稿/改写定稿/源稿.txt','正式提交稿':'manuscript_revision_v3_1.txt'}
def edit(src):
    text=(root/src).read_text(encoding='utf-8')
    main,refs=text.split('#1 参考文献\n')
    # [13] is inserted after the original APES article. The old [13]..[17] move up by one.
    def shift(m):
        return '['+re.sub(r'\d+',lambda k:str(int(k[0])+int(int(k[0])>=13)),m[0][1:-1])+']'
    main=re.sub(r'\[\d+(?:[,\-]\d+)*\]',shift,main)
    main=main.replace('（APES）方法[12]','（APES）方法[12-13]').replace('（APES）[12]','（APES）[12-13]')
    main=main.replace('文献[12]的秩-2','文献[13]的秩-2').replace('文献[12]秩-2','文献[13]秩-2')
    refs=refs.strip().splitlines()
    refs[9]=refs[9].replace('XIAO W M.','XIAO W.')
    refs.insert(12,'[13] LI H, LI J, STOICA P. Performance analysis of forward-backward matched-filterbank spectral estimators[J]. IEEE Transactions on Signal Processing, 1998, 46(7): 1954-1966.')
    refs.append('[19] KAUFMAN L. A variable projection method for solving separable nonlinear least squares problems[J]. BIT, 1975, 15(1): 49-57.')
    refs=[re.sub(r'^\[\d+\]',f'[{i}]',s) for i,s in enumerate(refs,1)]
    assert len(refs)==19
    main=main.replace('结合多角度观测区分无人机与飞鸟[4]','利用无人机和飞鸟模型的多角度回波进行特征融合分类[4]').replace('多角度无人机与飞鸟数据集构建','多角度无人机与飞鸟模型数据集构建')
    main=main.replace('后续可用多波段雷达实测回波[3-4]检验这两种情况。','文献[3]提供多波段无人机回波，文献[4]还包括飞鸟模型的多角度回波。验证参考泄漏和真实飞鸟的影响仍需相应的双通道与外场数据。')
    main=main.replace('后续可结合公开多波段低慢小雷达数据集[3-4]，进一步研究在线参考泄漏','可用文献[3]的无人机回波及文献[4]的无人机和飞鸟模型回波检验特征提取方法。后续还需采集相应的双通道与外场数据，研究在线参考泄漏')
    main=main.replace('随机参数测试集沿用相同分布：','测试集沿用上述目标参数分布，信噪比分别取 0、6、15 dB。')
    lines=[]
    for s in main.splitlines():
        if '校准集' in s and ('0.0858' in s or '0.0950' in s) and '阈值' in s and not any('本文自行设定' in z for z in lines):
            lines.append('下述目标频偏范围和 50 Hz 分界均为本文自行设定的仿真参数。判决阈值由模拟回波标定，分类结果仅评价这两类模型，不代表在文献[3-4]数据集上的测试成绩。')
        s=s.replace('记杂波为 $c(n)$','记缩放后的杂波为 $c(n)$').replace('舍弃起始 500 点瞬态以保证杂波平稳','舍去起始 500 点以减小瞬态影响')
        if s.startswith('= c(n)+'):
            s=r'''= c_0(n)+\sum_{i=1}^{3}a_i c_0(n-i)=\epsilon(n)
== \alpha=\frac{\sqrt{L_c P_s}\,10^{\mathrm{CSR}/20}}{\|h*c_0\|_2},\qquad c(n)=\alpha c_0(n)'''
        if s.startswith('其中系数 $a_i$'):
            s=r'''$c_0(n)$ 是单位功率白噪声驱动的原始杂波，$c(n)$ 是两路共用的缩放后杂波。$h$ 的四个抽头依次为 $1$、$0.65e^{j0.4}$、$-0.35e^{-j0.7}$、$0.20e^{j1.1}$。卷积后的范数只取与参考路对齐的 $L_c$ 点，包含首尾保护样本。由式（2）可得 $\|h*c\|_2^2/L_c=P_s10^{\mathrm{CSR}/10}$。这里的杂信比为插值和接收滤波前的标称值，取 25 dB。主路与参考路噪声分别为 $v(n)$ 和 $v_r(n)$，参考路不含目标，标称杂噪比为 35 dB。'''
        if '先经 64 阶海明窗抗镜像' in s:
            s=s.replace('先经 64 阶','先将两路杂波及参考噪声经 64 阶').replace('，再搬移至数字载波','，在主路叠加按 4 kHz 直接生成的目标分量，再搬移至数字载波')
        s=s.replace('经 4 倍插值上采样、正交混频','经正交混频')
        if '代入维纳—霍夫方程' in s:s=s.replace('利用长度','按从 1 开始的训练索引，利用长度')
        if '0.08/\\operatorname' in s and not s.startswith(';'):
            lines.append(r'在线算法按整段参考功率 $\widehat P_u=N_t^{-1}\sum_{n=1}^{N_t}|u(n)|^2$ 设定步长。滑动快拍对首尾样本的加权次数不同，有限记录上 $M\widehat P_u$ 通常只近似等于 $\operatorname{tr}(\widehat{\mathbf R}_u)$。式（3）的对角加载仍用样本矩阵的实际迹。')
        for v in ['0.08','0.25','0.02']:
            s=s.replace(v+r'/\operatorname{tr}(\widehat{\mathbf R}_u)',v+r'/(M\widehat P_u)')
        s=s.replace(r'3\times 10^{-7}/(P_u/100)',r'3\times 10^{-5}/\widehat P_u').replace(r'3\times 10^{-5}/P_u',r'3\times 10^{-5}/\widehat P_u').replace('（$P_u$ 为参考路功率）','').replace('泄漏 LMS 每次','泄漏 LMS 沿用定步长 LMS 的步长，每次').replace('泄漏 LMS（4.4.5 节）：权值','泄漏 LMS（4.4.5 节）沿用定步长 LMS 的步长，权值')
        if s.startswith('式中 $\\mathbf V_D') or s.startswith('矩阵 $\\mathbf V_D'):
            s=r'式（4）要求所选基列满秩，且投影协方差矩阵可逆。'+s
        if s.startswith('测试段输出与输入 SINR'):
            s='式（5）以无噪目标为参照。分母是输出与理想目标之差的总能量，既反映残余杂波与噪声，也计入滤波造成的目标失真。'+s
        if '投影高斯—牛顿精调[18]' in s:
            s=s.replace('消去线性复幅度变量，对 $K$ 个连续频率执行最多 5 步投影高斯—牛顿精调[18]：','先按变量投影法[18]消去复幅度，再采用 Kaufman 的简化雅可比矩阵[19]，对连续频率作至多 5 步高斯—牛顿迭代。')
        if s.startswith('式中 $\\mathbf A=') and '导数矩阵' in s:
            s=s.replace('收敛后','迭代结束后')+r'''
令 $\mathbf A_k=\partial\mathbf A/\partial f_k$。当 $\mathbf A$ 满列秩、频率为实参数时，残差的负导数为 $-\partial\mathbf r/\partial f_k=\mathbf B_{:,k}+(\mathbf A^\dagger)^H\mathbf A_k^H\mathbf r$。式（10）只保留第一项。由于最小二乘残差满足 $\mathbf A^H\mathbf r=\mathbf 0$，第二项与残差正交。省去它保留了平方误差的一阶梯度，但可能改变迭代步长和方向。'''
        if s.startswith('|变步长 VSS-LMS'):s=s.replace('0.999 / 0.999','0.999 / 0.998')
        s=re.sub(r'(存档样本的逐帧最大频差约为|跨语言最大频差) \$[^$]+\$ Hz。',lambda m:r'存档样本与独立重跑的最大频差分别约为 $3.18\times10^{-12}$ Hz 和 $3.64\times10^{-12}$ Hz，均小于 $10^{-10}$ Hz。',s)
        lines.append(s)
    result='\n'.join(lines)+'\n#1 参考文献\n'+'\n'.join(refs)+'\n'
    assert '0.999 / 0.998' in result and '本文自行设定' in result and 'Kaufman' in result and '3.64\\times' in result
    return result
if __name__=='__main__':
    for k,src in editions.items():
        d=base/k
        d.mkdir(exist_ok=True)
        with (d/'源稿.txt').open('x',encoding='utf8') as f:f.write(edit(src))
